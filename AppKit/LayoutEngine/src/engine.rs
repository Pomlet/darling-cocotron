// A layout engine kept from one layout pass to the next. Each pass declares every constraint
// again under a stable key; the engine compares the declarations with what the solver holds and
// only applies the difference: a constraint whose constant alone changed (a frame or a window
// size, typically) is updated in place, a changed one is replaced, and those not declared again
// are removed. A pass that changes nothing costs no solver work at all.
//
// A required constraint that conflicts with the others is left out (broken) and reported once;
// it is tried again when its declaration changes or another constraint goes away.

use std::collections::HashMap;
use std::hash::{BuildHasherDefault, Hasher};

use crate::solver::{Error, Relation, Solver, Symbol, Tag};

pub type Key = (usize, u32);

#[derive(Clone, Debug, PartialEq)]
struct Declaration {
    terms: Vec<(Symbol, f64)>,
    constant: f64,
    relation: Relation,
    priority: f64,
}

impl Declaration {
    fn same_but_constant(&self, other: &Declaration) -> bool {
        self.terms == other.terms && self.relation == other.relation && self.priority == other.priority
    }
}

enum State {
    Installed(Tag),
    Broken,
    New,
}

struct Constraint {
    declared: Declaration,
    pending: Option<Declaration>,
    state: State,
    pass: u64,
}

#[derive(Default)]
struct FastHasher(u64);

impl Hasher for FastHasher {
    fn finish(&self) -> u64 {
        self.0
    }

    fn write(&mut self, bytes: &[u8]) {
        for &byte in bytes {
            self.write_u64(byte as u64);
        }
    }

    fn write_u32(&mut self, value: u32) {
        self.write_u64(value as u64);
    }

    fn write_usize(&mut self, value: usize) {
        self.write_u64(value as u64);
    }

    fn write_u64(&mut self, value: u64) {
        self.0 = (self.0.rotate_left(5) ^ value).wrapping_mul(0x517c_c1b7_2722_0a95);
    }
}

type FastMap<K, V> = HashMap<K, V, BuildHasherDefault<FastHasher>>;

#[derive(Default)]
pub struct Engine {
    solver: Solver,
    variables: FastMap<Key, Symbol>,
    // The last pass that declared each variable, by symbol.
    variable_pass: Vec<u64>,
    constraints: FastMap<Key, Constraint>,
    pass: u64,
    declared: Vec<Key>,
    broken: Vec<Key>,
    terms: Vec<(Symbol, f64)>,
}

impl Engine {
    pub fn new() -> Engine {
        Engine { pass: 1, ..Engine::default() }
    }

    // Forgets every constraint and variable.
    pub fn reset(&mut self) {
        *self = Engine::new();
    }

    // Starts a pass: the constraints and variables declared until solve() replace the last pass's.
    pub fn begin(&mut self) {
        self.pass += 1;
        self.declared.clear();
        self.broken.clear();
    }

    // The variable for the key, kept from pass to pass while it is declared.
    pub fn variable(&mut self, key: Key) -> Symbol {
        let symbol = match self.variables.get(&key) {
            Some(&symbol) => symbol,
            None => {
                let symbol = self.solver.new_variable();
                self.variables.insert(key, symbol);
                symbol
            }
        };
        let index = symbol.0 as usize;
        if self.variable_pass.len() <= index {
            self.variable_pass.resize(index + 1, 0);
        }
        self.variable_pass[index] = self.pass;
        symbol
    }

    // Declares the constraint sum(coefficient * variable) + constant <relation> 0 at the priority
    // (1000 is required) for this pass. Variables come from variable() in the same pass.
    pub fn declare(&mut self, key: Key, terms: &[(Symbol, f64)], constant: f64, relation: Relation, priority: f64) {
        self.terms.clear();
        self.terms.extend_from_slice(terms);
        self.terms.sort_by_key(|term| term.0);
        let mut merged: Vec<(Symbol, f64)> = Vec::with_capacity(self.terms.len());
        for &(symbol, coefficient) in &self.terms {
            match merged.last_mut() {
                Some(last) if last.0 == symbol => last.1 += coefficient,
                _ => merged.push((symbol, coefficient)),
            }
        }
        merged.retain(|term| term.1 != 0.0);
        for term in &merged {
            if let Some(pass) = self.variable_pass.get_mut(term.0.0 as usize) {
                *pass = self.pass;
            }
        }
        let declaration = Declaration { terms: merged, constant, relation, priority };

        let pass = self.pass;
        match self.constraints.get_mut(&key) {
            Some(constraint) => {
                if constraint.pass != pass {
                    self.declared.push(key);
                }
                constraint.pass = pass;
                constraint.pending = (constraint.declared != declaration).then_some(declaration);
            }
            None => {
                self.declared.push(key);
                self.constraints.insert(key, Constraint { declared: declaration, pending: None, state: State::New,
                                                          pass });
            }
        }
    }

    // Brings the solver up to date with the pass's declarations and solves. On Err the engine
    // is reset and the caller starts over.
    pub fn solve(&mut self) -> Result<(), Error> {
        let result = self.update();
        if result.is_err() {
            self.reset();
        }
        result
    }

    // The required constraints this pass broke that were not broken before.
    pub fn newly_broken(&self) -> &[Key] {
        &self.broken
    }

    #[cfg(test)]
    pub fn check(&self) {
        self.solver.check_columns();
    }

    pub fn value(&self, variable: Symbol) -> f64 {
        self.solver.value(variable)
    }

    fn update(&mut self) -> Result<(), Error> {
        let pass = self.pass;
        // Whether something that can have broken a required constraint changed.
        let mut removed = false;

        // Constants first, while the tableau is still optimal.
        for key in &self.declared {
            let constraint = self.constraints.get_mut(key).unwrap();
            let (State::Installed(tag), Some(pending)) = (&constraint.state, &constraint.pending) else { continue };
            if !pending.same_but_constant(&constraint.declared) {
                continue;
            }
            match self.solver.set_constant(tag, constraint.declared.constant, pending.constant) {
                Ok(()) => {
                    constraint.declared = constraint.pending.take().unwrap();
                    removed = true;
                }
                Err(Error::Unsatisfiable) => {}
                Err(error) => return Err(error),
            }
        }

        // Constraints not declared again, then changed ones.
        let mut stale = Vec::new();
        for (key, constraint) in &self.constraints {
            if constraint.pass != pass {
                stale.push(*key);
            }
        }
        for key in stale {
            if let State::Installed(tag) = self.constraints.remove(&key).unwrap().state {
                self.solver.remove(&tag)?;
                removed = true;
            }
        }
        for key in &self.declared {
            let constraint = self.constraints.get_mut(key).unwrap();
            let Some(pending) = constraint.pending.take() else { continue };
            constraint.declared = pending;
            if let State::Installed(tag) = constraint.state {
                self.solver.remove(&tag)?;
                removed = true;
            }
            constraint.state = State::New;
        }

        let (solver, variable_pass) = (&mut self.solver, &self.variable_pass);
        self.variables.retain(|_, symbol| {
            if variable_pass[symbol.0 as usize] == pass {
                return true;
            }
            solver.release_variable(*symbol);
            false
        });

        // New and changed constraints in the order declared; broken ones again once something
        // that may have broken them is gone.
        for key in &self.declared {
            let constraint = self.constraints.get_mut(key).unwrap();
            let was_broken = matches!(constraint.state, State::Broken);
            if matches!(constraint.state, State::Installed(_)) || (was_broken && !removed) {
                continue;
            }
            let declared = &constraint.declared;
            match self.solver.add(&declared.terms, declared.constant, declared.relation, declared.priority) {
                Ok(tag) => constraint.state = State::Installed(tag),
                Err(Error::Unsatisfiable) => {
                    if !was_broken {
                        self.broken.push(*key);
                    }
                    constraint.state = State::Broken;
                }
                Err(error) => return Err(error),
            }
        }

        self.solver.optimize()
    }
}

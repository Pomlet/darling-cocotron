use crate::engine::Engine;
use crate::solver::{REQUIRED, Relation, Solver, Symbol};

const EQ: Relation = Relation::Equal;
const LE: Relation = Relation::LessOrEqual;
const GE: Relation = Relation::GreaterOrEqual;

fn close(a: f64, b: f64) -> bool {
    (a - b).abs() <= 1e-6 * a.abs().max(b.abs()).max(1.0)
}

#[test]
fn solves_required_and_optional_constraints() {
    let mut solver = Solver::new();
    let (x, y) = (solver.new_variable(), solver.new_variable());
    solver.add(&[(x, 1.0)], -10.0, GE, REQUIRED).unwrap();
    solver.add(&[(y, 1.0), (x, -1.0)], -5.0, EQ, REQUIRED).unwrap();
    solver.add(&[(x, 1.0)], 0.0, EQ, 500.0).unwrap();
    solver.optimize().unwrap();
    assert!(close(solver.value(x), 10.0));
    assert!(close(solver.value(y), 15.0));
}

#[test]
fn a_higher_priority_outweighs_any_number_of_lower_ones() {
    let mut solver = Solver::new();
    let x = solver.new_variable();
    solver.add(&[(x, 1.0)], -100.0, EQ, 500.0).unwrap();
    for _ in 0..10 {
        solver.add(&[(x, 1.0)], 0.0, EQ, 499.0).unwrap();
    }
    solver.optimize().unwrap();
    assert!(close(solver.value(x), 100.0));
}

#[test]
fn errors_of_one_priority_are_summed() {
    let mut solver = Solver::new();
    let x = solver.new_variable();
    solver.add(&[(x, 1.0)], -100.0, EQ, 250.0).unwrap();
    solver.add(&[(x, 1.0)], 0.0, EQ, 250.0).unwrap();
    solver.add(&[(x, 1.0)], 0.0, EQ, 250.0).unwrap();
    solver.optimize().unwrap();
    assert!(close(solver.value(x), 0.0));
}

#[test]
fn a_conflicting_required_constraint_is_refused() {
    let mut solver = Solver::new();
    let x = solver.new_variable();
    solver.add(&[(x, 1.0)], -10.0, EQ, REQUIRED).unwrap();
    assert!(solver.add(&[(x, 1.0)], -20.0, EQ, REQUIRED).is_err());
    assert!(solver.add(&[(x, 1.0)], -20.0, GE, REQUIRED).is_err());
    solver.add(&[(x, 1.0)], -5.0, GE, REQUIRED).unwrap();
    solver.optimize().unwrap();
    assert!(close(solver.value(x), 10.0));
}

#[test]
fn changing_a_constant_in_place_matches_adding_it() {
    let mut solver = Solver::new();
    let (x, w) = (solver.new_variable(), solver.new_variable());
    let width = solver.add(&[(w, 1.0)], -300.0, EQ, REQUIRED).unwrap();
    solver.add(&[(x, 1.0)], -20.0, GE, REQUIRED).unwrap();
    solver.add(&[(x, 1.0), (w, -0.5)], 0.0, EQ, 750.0).unwrap();
    solver.optimize().unwrap();
    assert!(close(solver.value(x), 150.0));
    solver.set_constant(&width, -300.0, -30.0).unwrap();
    solver.optimize().unwrap();
    assert!(close(solver.value(x), 20.0));
    assert!(close(solver.value(w), 30.0));
    assert!(solver.set_constant(&width, -30.0, -30.0).is_ok());
}

#[test]
fn an_impossible_constant_change_is_undone() {
    let mut solver = Solver::new();
    let (x, w) = (solver.new_variable(), solver.new_variable());
    let width = solver.add(&[(w, 1.0)], -300.0, EQ, REQUIRED).unwrap();
    solver.add(&[(x, 1.0)], -20.0, GE, REQUIRED).unwrap();
    solver.add(&[(w, 1.0), (x, -1.0)], 0.0, GE, REQUIRED).unwrap();
    solver.optimize().unwrap();
    assert!(solver.set_constant(&width, -300.0, -10.0).is_err());
    solver.optimize().unwrap();
    assert!(close(solver.value(w), 300.0));
}

#[test]
fn a_constant_change_against_a_redundant_equality_is_refused() {
    let mut solver = Solver::new();
    let (x, y) = (solver.new_variable(), solver.new_variable());
    let pin = solver.add(&[(x, 1.0)], -10.0, EQ, REQUIRED).unwrap();
    solver.add(&[(y, 1.0), (x, -1.0)], 0.0, EQ, REQUIRED).unwrap();
    solver.add(&[(y, 1.0)], -10.0, EQ, REQUIRED).unwrap();
    solver.optimize().unwrap();
    assert!(solver.set_constant(&pin, -10.0, -20.0).is_err());
    solver.optimize().unwrap();
    assert!(close(solver.value(x), 10.0) && close(solver.value(y), 10.0));
}

#[test]
fn engine_reports_a_broken_constraint_once_and_retries_it() {
    let mut engine = Engine::new();
    let pass = |engine: &mut Engine, with_pin: bool| {
        engine.begin();
        let x = engine.variable((1, 0));
        engine.declare((1, 0), &[(x, 1.0)], -10.0, EQ, REQUIRED);
        if with_pin {
            engine.declare((2, 0), &[(x, 1.0)], -20.0, EQ, REQUIRED);
        }
        engine.solve().unwrap();
        (engine.value(x), engine.newly_broken().to_vec())
    };
    assert_eq!(pass(&mut engine, true), (10.0, vec![(2, 0)]));
    assert_eq!(pass(&mut engine, true), (10.0, vec![]));

    engine.begin();
    let x = engine.variable((1, 0));
    engine.declare((2, 0), &[(x, 1.0)], -20.0, EQ, REQUIRED);
    engine.solve().unwrap();
    assert!(close(engine.value(x), 20.0));
    assert!(engine.newly_broken().is_empty());
}

#[test]
fn engine_updates_a_changed_constant_and_releases_unused_variables() {
    let mut engine = Engine::new();
    for (width, extra) in [(300.0, true), (500.0, false), (200.0, true)] {
        engine.begin();
        let w = engine.variable((1, 2));
        let x = engine.variable((1, 0));
        engine.declare((1, 0), &[(w, 1.0)], -width, EQ, REQUIRED);
        engine.declare((1, 1), &[(x, 2.0), (w, -1.0)], 0.0, EQ, 500.0);
        if extra {
            let y = engine.variable((2, 0));
            engine.declare((2, 0), &[(y, 1.0), (x, -1.0)], -1.0, EQ, REQUIRED);
            engine.solve().unwrap();
            assert!(close(engine.value(y), width / 2.0 + 1.0));
        } else {
            engine.solve().unwrap();
        }
        assert!(close(engine.value(x), width / 2.0));
    }
}

// A small deterministic generator for the randomised tests.
struct Random(u64);

impl Random {
    fn next(&mut self) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0
    }

    fn below(&mut self, n: u64) -> u64 {
        self.next() % n
    }
}

#[derive(Clone)]
struct Spec {
    id: u32,
    terms: Vec<(usize, f64)>,
    constant: f64,
    relation: Relation,
    priority: f64,
}

const PRIORITIES: [f64; 5] = [REQUIRED, 999.0, 750.0, 500.0, 250.0];

// Random constraints between n variables; the required ones all hold at a hidden point, so
// they never conflict.
fn random_spec(random: &mut Random, point: &[f64]) -> Spec {
    let mut terms = Vec::new();
    for _ in 0..1 + random.below(3) {
        let coefficient = [1.0, -1.0, 0.5, 2.0][random.below(4) as usize];
        terms.push((random.below(point.len() as u64) as usize, coefficient));
    }
    let relation = [EQ, LE, GE][random.below(3) as usize];
    let priority = PRIORITIES[random.below(PRIORITIES.len() as u64) as usize];
    let at_point: f64 = terms.iter().map(|&(v, c)| c * point[v]).sum();
    let constant = if priority == REQUIRED {
        let slack = random.below(20) as f64;
        match relation {
            Relation::Equal => -at_point,
            Relation::LessOrEqual => -at_point - slack,
            Relation::GreaterOrEqual => -at_point + slack,
        }
    } else {
        random.below(400) as f64 - 200.0
    };
    Spec { id: random.next() as u32, terms, constant, relation, priority }
}

fn objective_of(specs: &[Spec], values: &[f64]) -> Vec<f64> {
    PRIORITIES[1..].iter().map(|&priority| {
        specs.iter().filter(|spec| spec.priority == priority).map(|spec| {
            let residual: f64 = spec.terms.iter().map(|&(v, c)| c * values[v]).sum::<f64>() + spec.constant;
            match spec.relation {
                Relation::Equal => residual.abs(),
                Relation::LessOrEqual => residual.max(0.0),
                Relation::GreaterOrEqual => (-residual).max(0.0),
            }
        }).sum()
    }).collect()
}

fn holds(specs: &[Spec], values: &[f64]) -> bool {
    specs.iter().filter(|spec| spec.priority == REQUIRED).all(|spec| {
        let residual: f64 = spec.terms.iter().map(|&(v, c)| c * values[v]).sum::<f64>() + spec.constant;
        match spec.relation {
            Relation::Equal => residual.abs() < 1e-6,
            Relation::LessOrEqual => residual < 1e-6,
            Relation::GreaterOrEqual => residual > -1e-6,
        }
    })
}

fn solve_fresh(specs: &[Spec], variables: usize) -> Vec<f64> {
    let mut engine = Engine::new();
    engine.begin();
    let symbols: Vec<Symbol> = (0..variables).map(|v| engine.variable((0, v as u32))).collect();
    for (index, spec) in specs.iter().enumerate() {
        let terms: Vec<(Symbol, f64)> = spec.terms.iter().map(|&(v, c)| (symbols[v], c)).collect();
        engine.declare((1, index as u32), &terms, spec.constant, spec.relation, spec.priority);
    }
    engine.solve().unwrap();
    assert!(engine.newly_broken().is_empty());
    symbols.iter().map(|&s| engine.value(s)).collect()
}

// The lexicographic optimum found another way: one priority at a time, each as a single
// objective, with the errors as explicit variables and the higher priorities' sums held at the
// optimum they reached.
fn lexicographic_reference(specs: &[Spec], variables: usize) -> Vec<f64> {
    let mut reached = Vec::new();
    for &priority in &PRIORITIES[1..] {
        let mut solver = Solver::new();
        let symbols: Vec<Symbol> = (0..variables).map(|_| solver.new_variable()).collect();
        let mut sums: Vec<Vec<(Symbol, f64)>> = vec![Vec::new(); PRIORITIES.len()];
        for spec in specs {
            let mut terms: Vec<(Symbol, f64)> = spec.terms.iter().map(|&(v, c)| (symbols[v], c)).collect();
            if spec.priority == REQUIRED {
                solver.add(&terms, spec.constant, spec.relation, REQUIRED).unwrap();
                continue;
            }
            let level = PRIORITIES.iter().position(|&p| p == spec.priority).unwrap();
            // residual = plus - minus, the error being plus + minus (only the violating side
            // for an inequality).
            let plus = solver.new_variable();
            let minus = solver.new_variable();
            solver.add(&[(plus, 1.0)], 0.0, GE, REQUIRED).unwrap();
            solver.add(&[(minus, 1.0)], 0.0, GE, REQUIRED).unwrap();
            terms.push((plus, -1.0));
            terms.push((minus, 1.0));
            solver.add(&terms, spec.constant, EQ, REQUIRED).unwrap();
            match spec.relation {
                Relation::Equal => sums[level].extend([(plus, 1.0), (minus, 1.0)]),
                Relation::LessOrEqual => sums[level].push((plus, 1.0)),
                Relation::GreaterOrEqual => sums[level].push((minus, 1.0)),
            }
        }
        let current = PRIORITIES.iter().position(|&p| p == priority).unwrap();
        for (level, &optimum) in reached.iter().enumerate() {
            solver.add(&sums[level + 1], -(optimum + 1e-7), LE, REQUIRED).unwrap();
        }
        let objective = solver.new_variable();
        let mut definition = sums[current].clone();
        definition.push((objective, -1.0));
        solver.add(&definition, 0.0, EQ, REQUIRED).unwrap();
        solver.add(&[(objective, 1.0)], 0.0, EQ, 1.0).unwrap();
        solver.optimize().unwrap();
        reached.push(solver.value(objective));
    }
    reached
}

#[test]
fn random_problems_reach_the_lexicographic_optimum() {
    let mut random = Random(0x9e37_79b9_7f4a_7c15);
    for _ in 0..300 {
        let variables = 2 + random.below(6) as usize;
        let point: Vec<f64> = (0..variables).map(|_| random.below(200) as f64).collect();
        let specs: Vec<Spec> = (0..2 + random.below(12)).map(|_| random_spec(&mut random, &point)).collect();
        let values = solve_fresh(&specs, variables);
        assert!(holds(&specs, &values));
        let reached = objective_of(&specs, &values);
        let reference = lexicographic_reference(&specs, variables);
        for (a, b) in reached.iter().zip(&reference) {
            assert!(close(*a, *b), "reached {reached:?}, reference {reference:?}");
        }
    }
}

#[test]
fn incremental_passes_match_solving_from_scratch() {
    let mut random = Random(0x2545_f491_4f6c_dd1d);
    for _ in 0..60 {
        let variables = 3 + random.below(10) as usize;
        let mut point: Vec<f64> = (0..variables).map(|_| random.below(200) as f64).collect();
        let mut specs: Vec<Spec> = (0..5 + random.below(25)).map(|_| random_spec(&mut random, &point)).collect();
        let mut engine = Engine::new();
        for _ in 0..30 {
            // Move the hidden point, as a window resize moves frames: required constants follow it.
            let moved = random.below(variables as u64) as usize;
            let shift = random.below(50) as f64 - 25.0;
            point[moved] += shift;
            for spec in &mut specs {
                if spec.priority == REQUIRED {
                    let c: f64 = spec.terms.iter().filter(|t| t.0 == moved).map(|t| t.1).sum();
                    spec.constant -= c * shift;
                }
            }
            match random.below(4) {
                0 if specs.len() > 2 => {
                    specs.remove(random.below(specs.len() as u64) as usize);
                }
                1 => specs.push(random_spec(&mut random, &point)),
                2 => {
                    let index = random.below(specs.len() as u64) as usize;
                    if specs[index].priority != REQUIRED {
                        specs[index].constant += random.below(60) as f64 - 30.0;
                    }
                }
                _ => {}
            }

            engine.begin();
            let symbols: Vec<Symbol> = (0..variables).map(|v| engine.variable((0, v as u32))).collect();
            for spec in &specs {
                let terms: Vec<(Symbol, f64)> = spec.terms.iter().map(|&(v, c)| (symbols[v], c)).collect();
                engine.declare((1, spec.id), &terms, spec.constant, spec.relation, spec.priority);
            }
            engine.solve().unwrap();
            engine.check();
            assert!(engine.newly_broken().is_empty());
            let values: Vec<f64> = symbols.iter().map(|&s| engine.value(s)).collect();
            assert!(holds(&specs, &values));
            let fresh = solve_fresh(&specs, variables);
            let (incremental, scratch) = (objective_of(&specs, &values), objective_of(&specs, &fresh));
            for (a, b) in incremental.iter().zip(&scratch) {
                assert!(close(*a, *b), "incremental {incremental:?}, from scratch {scratch:?}");
            }
        }
    }
}

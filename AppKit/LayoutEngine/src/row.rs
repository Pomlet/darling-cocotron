// A row of the tableau: constant + sum of coefficient * symbol, the cells sorted by symbol.

use crate::solver::Symbol;

const EPSILON: f64 = 1.0e-8;

pub fn near_zero(value: f64) -> bool {
    value.abs() < EPSILON
}

#[derive(Clone, Debug, Default)]
pub struct Row {
    pub constant: f64,
    pub cells: Vec<(Symbol, f64)>,
}

impl Row {
    pub fn new(constant: f64) -> Row {
        Row { constant, cells: Vec::new() }
    }

    pub fn coefficient(&self, symbol: Symbol) -> f64 {
        match self.cells.binary_search_by_key(&symbol, |cell| cell.0) {
            Ok(index) => self.cells[index].1,
            Err(_) => 0.0,
        }
    }

    pub fn contains(&self, symbol: Symbol) -> bool {
        self.cells.binary_search_by_key(&symbol, |cell| cell.0).is_ok()
    }

    pub fn insert_symbol(&mut self, symbol: Symbol, coefficient: f64) {
        match self.cells.binary_search_by_key(&symbol, |cell| cell.0) {
            Ok(index) => {
                self.cells[index].1 += coefficient;
                if near_zero(self.cells[index].1) {
                    self.cells.remove(index);
                }
            }
            Err(index) => {
                if !near_zero(coefficient) {
                    self.cells.insert(index, (symbol, coefficient));
                }
            }
        }
    }

    // Adds other * coefficient, merging the sorted cells.
    pub fn insert_row(&mut self, other: &Row, coefficient: f64) {
        self.merge(other, coefficient, &mut |_, _| {});
    }

    // insert_row that reports each symbol the row gains (true) or loses (false).
    pub fn merge(&mut self, other: &Row, coefficient: f64, changed: &mut impl FnMut(Symbol, bool)) {
        self.constant += other.constant * coefficient;
        if other.cells.len() == 1 {
            let (symbol, value) = other.cells[0];
            let had = self.contains(symbol);
            self.insert_symbol(symbol, value * coefficient);
            if had != self.contains(symbol) {
                changed(symbol, !had);
            }
            return;
        }
        let mut merged = Vec::with_capacity(self.cells.len() + other.cells.len());
        let (mut mine, mut theirs) = (self.cells.iter().peekable(), other.cells.iter().peekable());
        loop {
            match (mine.peek(), theirs.peek()) {
                (Some(a), Some(b)) if a.0 == b.0 => {
                    let cell = (a.0, a.1 + b.1 * coefficient);
                    mine.next();
                    theirs.next();
                    if near_zero(cell.1) {
                        changed(cell.0, false);
                    } else {
                        merged.push(cell);
                    }
                }
                (Some(a), Some(b)) if a.0 < b.0 => merged.push(*mine.next().unwrap()),
                (Some(_), Some(b)) | (None, Some(b)) => {
                    let cell = (b.0, b.1 * coefficient);
                    theirs.next();
                    if !near_zero(cell.1) {
                        changed(cell.0, true);
                        merged.push(cell);
                    }
                }
                (Some(_), None) => merged.push(*mine.next().unwrap()),
                (None, None) => break,
            }
        }
        self.cells = merged;
    }

    pub fn remove(&mut self, symbol: Symbol) -> Option<f64> {
        match self.cells.binary_search_by_key(&symbol, |cell| cell.0) {
            Ok(index) => Some(self.cells.remove(index).1),
            Err(_) => None,
        }
    }

    pub fn reverse_sign(&mut self) {
        self.constant = -self.constant;
        for cell in &mut self.cells {
            cell.1 = -cell.1;
        }
    }

    // Rewrites 0 = row as symbol = row', the symbol removed.
    pub fn solve_for(&mut self, symbol: Symbol) {
        let coefficient = -1.0 / self.remove(symbol).expect("symbol in row");
        self.constant *= coefficient;
        for cell in &mut self.cells {
            cell.1 *= coefficient;
        }
    }

    // Rewrites lhs = row, which contains rhs, as rhs = row'.
    pub fn solve_for_pair(&mut self, lhs: Symbol, rhs: Symbol) {
        self.insert_symbol(lhs, -1.0);
        self.solve_for(rhs);
    }

    // Replaces symbol by the row it equals; returns whether the row held it.
    pub fn substitute(&mut self, symbol: Symbol, row: &Row) -> bool {
        match self.remove(symbol) {
            Some(coefficient) => {
                self.insert_row(row, coefficient);
                true
            }
            None => false,
        }
    }
}

// An incremental simplex tableau in the manner of Cassowary (Badros, Borning and Stuckey, 2001),
// with one objective row per priority. The objective is minimised lexicographically, highest
// priority first, so no amount of error at a lower priority is traded for error at a higher one.
//
// Required constraints are rows with a slack or a dummy marker; optional ones also get error
// symbols, which their priority's objective row sums. Constraints are added and removed one at a
// time, and a constraint's constant can be changed in place: its marker absorbs the change, and a
// dual simplex restores feasibility while the tableau stays optimal.
//
// Each symbol keeps the list of rows it appears in, so a pivot touches only the rows that
// mention the entering symbol instead of every row.

use crate::row::{Row, near_zero};

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Debug)]
pub struct Symbol(pub u32);

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Kind {
    External,
    Slack,
    Error,
    Dummy,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Relation {
    Equal,
    LessOrEqual,
    GreaterOrEqual,
}

pub const REQUIRED: f64 = 1000.0;

#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    // The required constraints cannot hold together.
    Unsatisfiable,
    // The tableau lost an invariant; it has to be made again.
    Internal,
}

// What a constraint added to the tableau: its marker and, for an optional constraint, a second
// error symbol. coefficient is the marker's in the constraint's own equation.
#[derive(Clone, Copy, Debug)]
pub struct Tag {
    marker: Symbol,
    other: Option<Symbol>,
    marker_coefficient: f64,
    other_coefficient: f64,
    priority: f64,
}

struct Level {
    priority: f64,
    row: Row,
    users: u32,
}

const NONE: u32 = u32::MAX;
const MAX_PIVOTS: usize = 1_000_000;

#[derive(Default)]
pub struct Solver {
    kinds: Vec<Kind>,
    // By symbol: the slot of the row it is basic in, or NONE.
    basic: Vec<u32>,
    // By symbol: the slots of the rows it appears in.
    columns: Vec<Vec<u32>>,
    free: Vec<u32>,
    // Rows by slot; a free slot's basic symbol is NONE.
    rows: Vec<Row>,
    row_basic: Vec<Symbol>,
    free_slots: Vec<u32>,
    // Highest priority first.
    levels: Vec<Level>,
    artificial: Option<Row>,
    infeasible: Vec<Symbol>,
}

impl Solver {
    pub fn new() -> Solver {
        Solver::default()
    }

    pub fn new_variable(&mut self) -> Symbol {
        self.new_symbol(Kind::External)
    }

    // The variable must be in no constraint any more.
    pub fn release_variable(&mut self, variable: Symbol) {
        self.release(variable);
    }

    pub fn value(&self, variable: Symbol) -> f64 {
        match self.row_of(variable) {
            Some(index) => self.rows[index].constant,
            None => 0.0,
        }
    }

    pub fn add(&mut self, terms: &[(Symbol, f64)], constant: f64, relation: Relation,
               priority: f64) -> Result<Tag, Error> {
        let required = priority >= REQUIRED;
        let mut row = Row::new(constant);
        for &(symbol, coefficient) in terms {
            match self.row_of(symbol) {
                Some(index) => row.insert_row(&self.rows[index], coefficient),
                None => row.insert_symbol(symbol, coefficient),
            }
        }

        let tag = match relation {
            Relation::LessOrEqual | Relation::GreaterOrEqual => {
                let coefficient = if relation == Relation::LessOrEqual { 1.0 } else { -1.0 };
                let slack = self.new_symbol(Kind::Slack);
                row.insert_symbol(slack, coefficient);
                let other = (!required).then(|| {
                    let error = self.new_symbol(Kind::Error);
                    row.insert_symbol(error, -coefficient);
                    error
                });
                Tag { marker: slack, other, marker_coefficient: coefficient, other_coefficient: -coefficient,
                      priority }
            }
            Relation::Equal if required => {
                let dummy = self.new_symbol(Kind::Dummy);
                row.insert_symbol(dummy, 1.0);
                Tag { marker: dummy, other: None, marker_coefficient: 1.0, other_coefficient: 0.0, priority }
            }
            Relation::Equal => {
                let plus = self.new_symbol(Kind::Error);
                let minus = self.new_symbol(Kind::Error);
                row.insert_symbol(plus, -1.0);
                row.insert_symbol(minus, 1.0);
                Tag { marker: plus, other: Some(minus), marker_coefficient: -1.0, other_coefficient: 1.0,
                      priority }
            }
        };
        if !required {
            let level = self.level(priority);
            let level = &mut self.levels[level];
            level.users += 1;
            if relation == Relation::Equal {
                level.row.insert_symbol(tag.marker, 1.0);
            }
            if let Some(other) = tag.other {
                level.row.insert_symbol(other, 1.0);
            }
        }
        if row.constant < 0.0 {
            row.reverse_sign();
        }

        let mut subject = self.choose_subject(&row, &tag);
        if subject.is_none() && row.cells.iter().all(|&(symbol, _)| self.kind(symbol) == Kind::Dummy) {
            if !near_zero(row.constant) {
                self.release(tag.marker);
                return Err(Error::Unsatisfiable);
            }
            subject = Some(tag.marker);
        }
        match subject {
            Some(subject) => {
                row.solve_for(subject);
                self.substitute(subject, &row);
                self.insert_row(subject, row);
            }
            None => {
                if !self.add_with_artificial(row)? {
                    self.release(tag.marker);
                    return Err(Error::Unsatisfiable);
                }
            }
        }
        Ok(tag)
    }

    pub fn remove(&mut self, tag: &Tag) -> Result<(), Error> {
        if tag.priority < REQUIRED {
            let level = self.level_index(tag.priority).ok_or(Error::Internal)?;
            for symbol in [Some(tag.marker), tag.other].into_iter().flatten() {
                if self.kind(symbol) != Kind::Error {
                    continue;
                }
                match self.row_of(symbol) {
                    Some(index) => self.levels[level].row.insert_row(&self.rows[index], -1.0),
                    None => self.levels[level].row.insert_symbol(symbol, -1.0),
                }
            }
            self.levels[level].users -= 1;
            if self.levels[level].users == 0 {
                self.levels.remove(level);
            }
        }

        match self.row_of(tag.marker) {
            Some(index) => {
                self.take_row(index);
            }
            None => {
                let index = self.marker_leaving_row(tag.marker).ok_or(Error::Internal)?;
                let (leaving, mut row) = self.take_row(index);
                row.solve_for_pair(leaving, tag.marker);
                self.substitute(tag.marker, &row);
            }
        }
        self.free_symbol(tag.marker);
        if let Some(other) = tag.other {
            self.release(other);
        }
        Ok(())
    }

    // Changes the constraint's constant from `from` to `to`, keeping the tableau optimal. On
    // Unsatisfiable the change is undone and the tableau is as before.
    pub fn set_constant(&mut self, tag: &Tag, from: f64, to: f64) -> Result<(), Error> {
        if self.shift_constant(tag, to - from) && self.dual_optimize().is_ok() {
            return Ok(());
        }
        // Dual pivots may have changed the basis: queue every row the old constant leaves infeasible.
        self.shift_constant(tag, from - to);
        for (index, row) in self.rows.iter().enumerate() {
            let basic = self.row_basic[index];
            if basic.0 != NONE && self.kind(basic) != Kind::External && row.constant < 0.0 {
                self.infeasible.push(basic);
            }
        }
        if self.dual_optimize().is_err() {
            return Err(Error::Internal);
        }
        Err(Error::Unsatisfiable)
    }

    // Minimises the objective, highest priority first.
    pub fn optimize(&mut self) -> Result<(), Error> {
        for _ in 0..MAX_PIVOTS {
            let Some(entering) = self.lexicographic_entering() else { return Ok(()) };
            let index = self.leaving_row(entering).ok_or(Error::Internal)?;
            self.pivot(index, entering);
        }
        Err(Error::Internal)
    }

    // The objective value reached at each priority, highest first.
    pub fn objective(&self) -> Vec<(f64, f64)> {
        self.levels.iter().map(|level| (level.priority, level.row.constant)).collect()
    }

    // Substitutes the change of the constraint's constant into its marker (or second error
    // symbol), queueing the rows it leaves infeasible. Returns false when a row that cannot be
    // made feasible is left inconsistent.
    fn shift_constant(&mut self, tag: &Tag, delta: f64) -> bool {
        // The equation's marker m becomes m' + delta / coefficient.
        if let Some(index) = self.row_of(tag.marker) {
            return self.shift_row(index, -delta / tag.marker_coefficient);
        }
        if let Some(other) = tag.other
            && let Some(index) = self.row_of(other)
        {
            return self.shift_row(index, -delta / tag.other_coefficient);
        }
        let shift = delta / tag.marker_coefficient;
        let mut consistent = true;
        let column = std::mem::take(&mut self.columns[tag.marker.0 as usize]);
        for &slot in &column {
            let coefficient = self.rows[slot as usize].coefficient(tag.marker);
            if !self.shift_row(slot as usize, coefficient * shift) {
                consistent = false;
            }
        }
        self.columns[tag.marker.0 as usize] = column;
        consistent
    }

    fn shift_row(&mut self, index: usize, amount: f64) -> bool {
        let basic = self.row_basic[index];
        let row = &mut self.rows[index];
        row.constant += amount;
        match self.kinds[basic.0 as usize] {
            Kind::External => true,
            Kind::Dummy => near_zero(row.constant),
            _ => {
                if row.constant < 0.0 {
                    self.infeasible.push(basic);
                }
                true
            }
        }
    }

    fn dual_optimize(&mut self) -> Result<(), Error> {
        let mut pivots = 0;
        while let Some(leaving) = self.infeasible.pop() {
            let Some(index) = self.row_of(leaving) else { continue };
            let row = &self.rows[index];
            if row.constant >= 0.0 || near_zero(row.constant) {
                continue;
            }
            let mut entering: Option<(Symbol, f64)> = None;
            for &(symbol, coefficient) in &row.cells {
                if coefficient <= 0.0 || self.kind(symbol) == Kind::Dummy {
                    continue;
                }
                if entering.is_none_or(|(best, best_coefficient)| {
                    self.ratio_less(symbol, coefficient, best, best_coefficient)
                }) {
                    entering = Some((symbol, coefficient));
                }
            }
            let Some((entering, _)) = entering else {
                self.infeasible.clear();
                return Err(Error::Unsatisfiable);
            };
            self.pivot(index, entering);
            pivots += 1;
            if pivots > MAX_PIVOTS {
                return Err(Error::Internal);
            }
        }
        Ok(())
    }

    // Whether a's objective coefficients divided by ca are lexicographically below b's by cb.
    fn ratio_less(&self, a: Symbol, ca: f64, b: Symbol, cb: f64) -> bool {
        for level in &self.levels {
            let ra = level.row.coefficient(a) / ca;
            let rb = level.row.coefficient(b) / cb;
            if !near_zero(ra - rb) {
                return ra < rb;
            }
        }
        a < b
    }

    // The lowest symbol whose objective coefficients are lexicographically negative: the first
    // priority that it changes it improves. Choosing the lowest symbol avoids cycling.
    fn lexicographic_entering(&self) -> Option<Symbol> {
        let mut entering: Option<Symbol> = None;
        for (index, level) in self.levels.iter().enumerate() {
            for &(symbol, coefficient) in &level.row.cells {
                if coefficient < 0.0
                    && entering.is_none_or(|best| symbol < best)
                    && self.kind(symbol) != Kind::Dummy
                    && self.levels[..index].iter().all(|higher| !higher.row.contains(symbol))
                {
                    entering = Some(symbol);
                }
            }
        }
        entering
    }

    fn leaving_row(&self, entering: Symbol) -> Option<usize> {
        let mut best: Option<(f64, Symbol, usize)> = None;
        for &slot in &self.columns[entering.0 as usize] {
            let index = slot as usize;
            let (row, basic) = (&self.rows[index], self.row_basic[index]);
            if self.kind(basic) == Kind::External {
                continue;
            }
            let coefficient = row.coefficient(entering);
            if coefficient >= 0.0 {
                continue;
            }
            let ratio = -row.constant / coefficient;
            if best.is_none_or(|(r, b, _)| ratio < r || (ratio == r && basic < b)) {
                best = Some((ratio, basic, index));
            }
        }
        best.map(|(_, _, index)| index)
    }

    // The row to pivot a non-basic marker into when its constraint is removed: the most
    // restricting row with a negative coefficient, else with a positive one, else any.
    fn marker_leaving_row(&self, marker: Symbol) -> Option<usize> {
        let (mut first, mut second, mut third) = (None, None, None);
        let (mut r1, mut r2) = (f64::MAX, f64::MAX);
        for &slot in &self.columns[marker.0 as usize] {
            let (index, row) = (slot as usize, &self.rows[slot as usize]);
            let coefficient = row.coefficient(marker);
            if self.kind(self.row_basic[index]) == Kind::External {
                third = Some(index);
            } else if coefficient < 0.0 {
                let ratio = -row.constant / coefficient;
                if ratio < r1 {
                    r1 = ratio;
                    first = Some(index);
                }
            } else {
                let ratio = row.constant / coefficient;
                if ratio < r2 {
                    r2 = ratio;
                    second = Some(index);
                }
            }
        }
        first.or(second).or(third)
    }

    fn choose_subject(&self, row: &Row, tag: &Tag) -> Option<Symbol> {
        if let Some(&(symbol, _)) = row.cells.iter().find(|&&(symbol, _)| self.kind(symbol) == Kind::External) {
            return Some(symbol);
        }
        for symbol in [Some(tag.marker), tag.other].into_iter().flatten() {
            if matches!(self.kind(symbol), Kind::Slack | Kind::Error) && row.coefficient(symbol) < 0.0 {
                return Some(symbol);
            }
        }
        None
    }

    // Adds a row without a subject by minimising an artificial variable for it. Returns whether
    // the row can hold; when it cannot, the tableau is left as before.
    fn add_with_artificial(&mut self, row: Row) -> Result<bool, Error> {
        let artificial = self.new_symbol(Kind::Slack);
        self.insert_row(artificial, row.clone());
        self.artificial = Some(row);

        let mut result = Ok(());
        let mut pivots = 0;
        loop {
            let objective = self.artificial.as_ref().unwrap();
            let entering = objective.cells.iter()
                .find(|&&(symbol, coefficient)| coefficient < 0.0 && self.kind(symbol) != Kind::Dummy)
                .map(|&(symbol, _)| symbol);
            let Some(entering) = entering else { break };
            let Some(index) = self.leaving_row(entering) else {
                result = Err(Error::Internal);
                break;
            };
            self.pivot(index, entering);
            pivots += 1;
            if pivots > MAX_PIVOTS {
                result = Err(Error::Internal);
                break;
            }
        }
        let success = near_zero(self.artificial.take().unwrap().constant);
        result?;

        if let Some(index) = self.row_of(artificial) {
            let (_, mut row) = self.take_row(index);
            if success && !row.cells.is_empty() {
                let entering = row.cells.iter()
                    .find(|&&(symbol, _)| matches!(self.kind(symbol), Kind::Slack | Kind::Error))
                    .map(|&(symbol, _)| symbol);
                match entering {
                    Some(entering) => {
                        row.solve_for_pair(artificial, entering);
                        self.substitute(entering, &row);
                        self.insert_row(entering, row);
                    }
                    None => {
                        self.release(artificial);
                        return Ok(false);
                    }
                }
            }
        }
        self.release(artificial);
        Ok(success)
    }

    fn pivot(&mut self, index: usize, entering: Symbol) {
        let (leaving, mut row) = self.take_row(index);
        row.solve_for_pair(leaving, entering);
        self.substitute(entering, &row);
        self.insert_row(entering, row);
    }

    fn substitute(&mut self, symbol: Symbol, row: &Row) {
        let mut column = std::mem::take(&mut self.columns[symbol.0 as usize]);
        for &slot in &column {
            let target = &mut self.rows[slot as usize];
            let coefficient = target.remove(symbol).expect("column lists the row");
            let columns = &mut self.columns;
            target.merge(row, coefficient, &mut |changed, gained| {
                let column = &mut columns[changed.0 as usize];
                if gained {
                    column.push(slot);
                } else {
                    let at = column.iter().position(|&s| s == slot).expect("column lists the row");
                    column.swap_remove(at);
                }
            });
            let (basic, negative) = (self.row_basic[slot as usize], target.constant < 0.0);
            if negative && self.kind(basic) != Kind::External {
                self.infeasible.push(basic);
            }
        }
        column.clear();
        self.columns[symbol.0 as usize] = column;
        for level in &mut self.levels {
            level.row.substitute(symbol, row);
        }
        if let Some(artificial) = &mut self.artificial {
            artificial.substitute(symbol, row);
        }
    }

    fn level_index(&self, priority: f64) -> Option<usize> {
        self.levels.binary_search_by(|level| priority.total_cmp(&level.priority)).ok()
    }

    fn level(&mut self, priority: f64) -> usize {
        match self.levels.binary_search_by(|level| priority.total_cmp(&level.priority)) {
            Ok(index) => index,
            Err(index) => {
                self.levels.insert(index, Level { priority, row: Row::new(0.0), users: 0 });
                index
            }
        }
    }

    fn kind(&self, symbol: Symbol) -> Kind {
        self.kinds[symbol.0 as usize]
    }

    fn row_of(&self, symbol: Symbol) -> Option<usize> {
        match self.basic[symbol.0 as usize] {
            NONE => None,
            index => Some(index as usize),
        }
    }

    fn insert_row(&mut self, basic: Symbol, row: Row) {
        let slot = match self.free_slots.pop() {
            Some(slot) => {
                self.row_basic[slot as usize] = basic;
                slot
            }
            None => {
                self.rows.push(Row::default());
                self.row_basic.push(basic);
                self.rows.len() as u32 - 1
            }
        };
        for &(symbol, _) in &row.cells {
            self.columns[symbol.0 as usize].push(slot);
        }
        self.rows[slot as usize] = row;
        self.basic[basic.0 as usize] = slot;
    }

    fn take_row(&mut self, index: usize) -> (Symbol, Row) {
        let row = std::mem::take(&mut self.rows[index]);
        for &(symbol, _) in &row.cells {
            let column = &mut self.columns[symbol.0 as usize];
            let at = column.iter().position(|&s| s as usize == index).expect("column lists the row");
            column.swap_remove(at);
        }
        let basic = std::mem::replace(&mut self.row_basic[index], Symbol(NONE));
        self.basic[basic.0 as usize] = NONE;
        self.free_slots.push(index as u32);
        (basic, row)
    }

    fn new_symbol(&mut self, kind: Kind) -> Symbol {
        match self.free.pop() {
            Some(id) => {
                self.kinds[id as usize] = kind;
                Symbol(id)
            }
            None => {
                self.kinds.push(kind);
                self.basic.push(NONE);
                self.columns.push(Vec::new());
                Symbol(self.kinds.len() as u32 - 1)
            }
        }
    }

    // Takes a symbol that no constraint mentions out of the tableau, dropping what rounding left
    // of it, and frees it.
    fn release(&mut self, symbol: Symbol) {
        if let Some(index) = self.row_of(symbol) {
            self.take_row(index);
        }
        let mut column = std::mem::take(&mut self.columns[symbol.0 as usize]);
        for &slot in &column {
            self.rows[slot as usize].remove(symbol);
        }
        column.clear();
        self.columns[symbol.0 as usize] = column;
        for level in &mut self.levels {
            level.row.remove(symbol);
        }
        self.free_symbol(symbol);
    }

    fn free_symbol(&mut self, symbol: Symbol) {
        debug_assert!(self.row_of(symbol).is_none());
        self.free.push(symbol.0);
    }

    // Panics unless every column lists exactly the rows its symbol appears in.
    #[cfg(test)]
    pub fn check_columns(&self) {
        for (symbol, column) in self.columns.iter().enumerate() {
            let mut listed: Vec<u32> = column.clone();
            listed.sort();
            let actual: Vec<u32> = (0..self.rows.len() as u32)
                .filter(|&slot| self.rows[slot as usize].contains(Symbol(symbol as u32)))
                .collect();
            assert_eq!(listed, actual, "column of symbol {symbol}");
        }
    }
}

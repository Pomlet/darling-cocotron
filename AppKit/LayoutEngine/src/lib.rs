// Linear constraint solving for Auto Layout: an incremental simplex solver with strict
// priorities (solver), a per-view engine that applies only what changed between layout passes
// (engine), and its C interface (ffi).

mod engine;
mod ffi;
mod row;
mod solver;

pub use engine::{Engine, Key};
pub use solver::{Error, REQUIRED, Relation, Solver, Symbol, Tag};

#[cfg(test)]
mod tests;

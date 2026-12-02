// The C interface; see pomlet_layout.h.

use crate::engine::Engine;
use crate::solver::{Relation, Symbol};

#[repr(C)]
pub struct Term {
    variable: u32,
    coefficient: f64,
}

#[unsafe(no_mangle)]
pub extern "C" fn pomlet_layout_new() -> *mut Engine {
    Box::into_raw(Box::new(Engine::new()))
}

/// # Safety
/// `engine` comes from pomlet_layout_new and is not used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pomlet_layout_free(engine: *mut Engine) {
    if !engine.is_null() {
        drop(unsafe { Box::from_raw(engine) });
    }
}

/// # Safety
/// `engine` comes from pomlet_layout_new.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pomlet_layout_reset(engine: *mut Engine) {
    unsafe { &mut *engine }.reset();
}

/// # Safety
/// `engine` comes from pomlet_layout_new.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pomlet_layout_begin(engine: *mut Engine) {
    unsafe { &mut *engine }.begin();
}

/// # Safety
/// `engine` comes from pomlet_layout_new.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pomlet_layout_variable(engine: *mut Engine, owner: usize, field: u32) -> u32 {
    unsafe { &mut *engine }.variable((owner, field)).0
}

/// # Safety
/// `engine` comes from pomlet_layout_new; `terms` points to `count` terms whose variables
/// pomlet_layout_variable returned in this pass.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pomlet_layout_declare(engine: *mut Engine, owner: usize, ordinal: u32, terms: *const Term,
                                              count: usize, constant: f64, relation: i32, priority: f64) {
    let terms = if count == 0 { &[][..] } else { unsafe { std::slice::from_raw_parts(terms, count) } };
    let terms: Vec<(Symbol, f64)> = terms.iter().map(|term| (Symbol(term.variable), term.coefficient)).collect();
    let relation = match relation {
        0 => Relation::Equal,
        r if r < 0 => Relation::LessOrEqual,
        _ => Relation::GreaterOrEqual,
    };
    unsafe { &mut *engine }.declare((owner, ordinal), &terms, constant, relation, priority);
}

/// # Safety
/// `engine` comes from pomlet_layout_new.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pomlet_layout_solve(engine: *mut Engine) -> bool {
    unsafe { &mut *engine }.solve().is_ok()
}

/// # Safety
/// `engine` comes from pomlet_layout_new; `owner` and `ordinal` are writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pomlet_layout_broken(engine: *const Engine, index: usize, owner: *mut usize,
                                             ordinal: *mut u32) -> bool {
    match unsafe { &*engine }.newly_broken().get(index) {
        Some(&(key_owner, key_ordinal)) => {
            unsafe {
                *owner = key_owner;
                *ordinal = key_ordinal;
            }
            true
        }
        None => false,
    }
}

/// # Safety
/// `engine` comes from pomlet_layout_new.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pomlet_layout_value(engine: *const Engine, variable: u32) -> f64 {
    unsafe { &*engine }.value(Symbol(variable))
}

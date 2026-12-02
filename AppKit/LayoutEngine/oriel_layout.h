// Incremental linear constraint solving with strict priorities (the Rust crate in this directory).
//
// An engine is kept from one layout pass to the next. A pass calls oriel_layout_begin, declares
// its variables and constraints under keys that stay the same from pass to pass, then calls
// oriel_layout_solve, which applies only what changed since the last pass. Constraints not
// declared in a pass are removed. A higher priority is always met before any lower one;
// 1000 is required.
#ifndef ORIEL_LAYOUT_H
#define ORIEL_LAYOUT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct OrielLayoutEngine OrielLayoutEngine;
typedef uint32_t OrielLayoutVariable;
typedef struct { OrielLayoutVariable variable; double coefficient; } OrielLayoutTerm;
// sum(coefficient * variable) + constant <relation> 0
enum { OrielLayoutLessOrEqual = -1, OrielLayoutEqual = 0, OrielLayoutGreaterOrEqual = 1 };

OrielLayoutEngine *oriel_layout_new(void);
void oriel_layout_free(OrielLayoutEngine *engine);
// Forgets every variable and constraint.
void oriel_layout_reset(OrielLayoutEngine *engine);
void oriel_layout_begin(OrielLayoutEngine *engine);
// The variable (owner, field), valid until the end of the next pass that does not declare it.
OrielLayoutVariable oriel_layout_variable(OrielLayoutEngine *engine, uintptr_t owner, uint32_t field);
void oriel_layout_declare(OrielLayoutEngine *engine, uintptr_t owner, uint32_t ordinal, const OrielLayoutTerm *terms,
                          size_t count, double constant, int relation, double priority);
// False when the engine failed internally; it is then reset.
bool oriel_layout_solve(OrielLayoutEngine *engine);
// The keys of the required constraints the last solve left out because they conflict, and that
// it did not leave out before.
bool oriel_layout_broken(const OrielLayoutEngine *engine, size_t index, uintptr_t *owner, uint32_t *ordinal);
double oriel_layout_value(const OrielLayoutEngine *engine, OrielLayoutVariable variable);

#ifdef __cplusplus
}
#endif
#endif

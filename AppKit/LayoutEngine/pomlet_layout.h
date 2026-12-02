// Incremental linear constraint solving with strict priorities (the Rust crate in this directory).
//
// An engine is kept from one layout pass to the next. A pass calls pomlet_layout_begin, declares
// its variables and constraints under keys that stay the same from pass to pass, then calls
// pomlet_layout_solve, which applies only what changed since the last pass. Constraints not
// declared in a pass are removed. A higher priority is always met before any lower one;
// 1000 is required.
#ifndef POMLET_LAYOUT_H
#define POMLET_LAYOUT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct PomletLayoutEngine PomletLayoutEngine;
typedef uint32_t PomletLayoutVariable;
typedef struct { PomletLayoutVariable variable; double coefficient; } PomletLayoutTerm;
// sum(coefficient * variable) + constant <relation> 0
enum { PomletLayoutLessOrEqual = -1, PomletLayoutEqual = 0, PomletLayoutGreaterOrEqual = 1 };

PomletLayoutEngine *pomlet_layout_new(void);
void pomlet_layout_free(PomletLayoutEngine *engine);
// Forgets every variable and constraint.
void pomlet_layout_reset(PomletLayoutEngine *engine);
void pomlet_layout_begin(PomletLayoutEngine *engine);
// The variable (owner, field), valid until the end of the next pass that does not declare it.
PomletLayoutVariable pomlet_layout_variable(PomletLayoutEngine *engine, uintptr_t owner, uint32_t field);
void pomlet_layout_declare(PomletLayoutEngine *engine, uintptr_t owner, uint32_t ordinal, const PomletLayoutTerm *terms,
                          size_t count, double constant, int relation, double priority);
// False when the engine failed internally; it is then reset.
bool pomlet_layout_solve(PomletLayoutEngine *engine);
// The keys of the required constraints the last solve left out because they conflict, and that
// it did not leave out before.
bool pomlet_layout_broken(const PomletLayoutEngine *engine, size_t index, uintptr_t *owner, uint32_t *ordinal);
double pomlet_layout_value(const PomletLayoutEngine *engine, PomletLayoutVariable variable);

#ifdef __cplusplus
}
#endif
#endif

#import "DarlingLayout.h"
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSLayoutGuide.h>
#import <AppKit/NSWindow.h>
#import "NSViewLayoutInternal.h"
#import "NSViewIntrinsicSize.h"
#import <Foundation/NSException.h>
#import <objc/runtime.h>
#include "LayoutEngine/pomlet_layout.h"
#include <set>
#include <vector>
#include <cmath>

// Layout guides take part as rectangles without a view. The solved frame
// is set on the guide, measured from its owning view's own origin.
@interface NSLayoutGuide (DarlingLayout)
- (void) setFrame: (NSRect) frame;
@end

// A guide whose frame something else sets, such as a window's content layout guide: layout reads
// it and places nothing on it.
@interface NSObject (DarlingFixedLayoutGuide)
- (BOOL) _hasFixedLayoutFrame;
@end

@interface NSWindow (DarlingLayout)
- (NSLayoutGuide *) _contentLayoutGuideIfMade;
- (uint64_t *) _layoutGenerationStorage;
- (NSRect) _contentViewFrame;
@end

@interface NSView (DarlingLayoutSafeArea)
- (NSLayoutGuide *) _safeAreaLayoutGuideIfMade;
@end

static BOOL hasFixedLayoutFrame(NSLayoutGuide *guide) {
    return [guide respondsToSelector: @selector(_hasFixedLayoutFrame)] && [guide _hasFixedLayoutFrame];
}

static uint64_t layoutGeneration = 1;   // advanced by every change
static uint64_t sharedGeneration = 1;   // of the last change that concerns every layout
static NSView *viewBeingPlaced;

void DarlingLayoutInputsChanged(void) {
    __atomic_store_n(&sharedGeneration, __atomic_add_fetch(&layoutGeneration, 1, __ATOMIC_RELAXED), __ATOMIC_RELAXED);
}

// A window records its own changes, so that an animation in one window does not
// lay out the others again.
void DarlingLayoutWindowInputsChanged(NSWindow *window) {
    if (window == nil) {
        DarlingLayoutInputsChanged();
        return;
    }
    __atomic_store_n([window _layoutGenerationStorage], __atomic_add_fetch(&layoutGeneration, 1, __ATOMIC_RELAXED),
                     __ATOMIC_RELAXED);
}

uint64_t DarlingLayoutGeneration(NSView *root) {
    NSWindow *window = [root window];
    if (window == nil)
        return __atomic_load_n(&layoutGeneration, __ATOMIC_RELAXED);
    return MAX(__atomic_load_n(&sharedGeneration, __ATOMIC_RELAXED),
               __atomic_load_n([window _layoutGenerationStorage], __ATOMIC_RELAXED));
}

BOOL DarlingLayoutIsPlacing(NSView *view) {
    return viewBeingPlaced != nil && view != nil && (view == viewBeingPlaced || [view isDescendantOf:viewBeingPlaced]);
}

namespace {
struct Var { PomletLayoutVariable id; };

// A linear expression over solver variables: sum(coefficient * variable) + constant.
struct Expr {
    static const int capacity = 16;
    PomletLayoutTerm terms[capacity];
    int count = 0;
    double constant = 0;

    Expr() {}
    Expr(double value) : constant(value) {}
    Expr(Var variable) : count(1) { terms[0] = {variable.id, 1.0}; }

    Expr &operator+=(const Expr &other) {
        if (count + other.count > capacity)
            [NSException raise:NSInternalInconsistencyException format:@"Layout expression too long"];
        for (int i = 0; i < other.count; ++i) terms[count++] = other.terms[i];
        constant += other.constant;
        return *this;
    }

    Expr &operator*=(double factor) {
        for (int i = 0; i < count; ++i) terms[i].coefficient *= factor;
        constant *= factor;
        return *this;
    }
};

Expr operator+(Expr a, const Expr &b) { return a += b; }
Expr operator*(Expr a, double factor) { return a *= factor; }
Expr operator-(const Expr &a, const Expr &b) { return a + b * -1.0; }

// expression <relation> 0 at a priority; 1000 is required.
struct Constraint {
    Expr expression;
    int relation;
    double priority = NSLayoutPriorityRequired;

    Constraint operator|(double priority) const {
        Constraint result = *this;
        result.priority = priority;
        return result;
    }
};

Constraint operator==(const Expr &a, const Expr &b) { return {a - b, PomletLayoutEqual}; }
Constraint operator<=(const Expr &a, const Expr &b) { return {a - b, PomletLayoutLessOrEqual}; }
Constraint operator>=(const Expr &a, const Expr &b) { return {a - b, PomletLayoutGreaterOrEqual}; }

struct Geometry { Var x, y, width, height; };

// The content view's size gives way only to required constraints, as the root's would: it is
// above every optional priority an application uses (at most 999).
const double almostRequired = 999.999;

// The ordinal of the constraint that stands for an NSLayoutConstraint, keyed by the
// NSLayoutConstraint; generated constraints count up from 0 under the item they belong to.
const uint32_t sourceOrdinal = UINT32_MAX;

// A constraint solver for one view's subtree that is kept from one pass to the next (see
// LayoutEngine/pomlet_layout.h). Each pass declares all constraints derived from the views again,
// each under a key that stays the same from pass to pass; the solver applies only what changed, so
// a pass that only resizes the root updates a few constants in place.
//
// Optional constraints are met by priority: a lower priority never at the expense of a higher one.
// A required constraint that conflicts with those declared before it is left out and logged.
//
// The vertical axis runs downwards from the root's top edge whatever the root's flippedness,
// so that a change of the root's height leaves the constraints of its subtree as they are.
class Engine {
public:
    enum Mode { LayoutMode, FitMode };

    explicit Engine(Mode mode) : mode(mode), solver(pomlet_layout_new()) {}
    ~Engine() { pomlet_layout_free(solver); }

    bool busy = false;

    // Whether a move of the view, in the tree of the window whose root this engine
    // lays out, can change a layout result. It cannot when the last pass found that the view's geometry
    // does not matter (see findRelevant) and nothing changed since, as every change of what makes a
    // view relevant (constraints, layout flags, guides, the view tree) advances the generation.
    bool placementMatters(NSView *view, uint64_t generation) const {
        return generation != relevantGeneration || lastRelevant.count(view) != 0;
    }

    // Solves with the root held at its bounds and sets the frames of the views laid out with
    // constraints, and of layout guides. With only set, it sets that view's frame and nothing else.
    void layout(NSView *view, NSView *only = nil) {
        Pass pass(*this, view);
        if ([constraints count] != 0 && solve())
            applyResults(only);
        pass.done = true;
    }

    // The root's size when it is pulled towards target at the given priority instead of being
    // held at its bounds. No view is changed. Returns false when the subtree has no constraints
    // and onlyWithConstraints is set, or when the solver failed.
    bool fit(NSView *view, NSSize target, double priority, bool onlyWithConstraints, NSSize *result) {
        Pass pass(*this, view);
        if (onlyWithConstraints && [constraints count] == 0) { pass.done = true; return false; }
        this->target = target;
        targetPriority = priority;
        if (!solve()) { pass.done = true; return false; }
        Geometry g = geometry(root);
        *result = NSMakeSize(value(g.width), value(g.height));
        pass.done = true;
        return true;
    }

private:
    Mode mode;
    PomletLayoutEngine *solver;
    // The relevant views of the last pass over a window's whole tree, and the generation it was made at.
    std::set<NSView *> lastRelevant;
    uint64_t relevantGeneration = 0;

    // Per pass.
    NSView *root = nil;
    std::vector<NSView *> traversal;
    std::vector<NSLayoutGuide *> guides;
    std::set<id> seen;
    std::set<NSView *> relevant;
    std::set<NSView *> unconstrained;
    uint64_t passGeneration = 0;
    NSMutableArray *constraints = nil;
    id generatedOwner = nil;
    uint32_t generatedOrdinal = 0;
    NSSize target = NSZeroSize;
    double targetPriority = 0;

    // Sets up and tears down one pass. A pass that ends with an exception leaves the solver
    // with a partial declaration, so it starts over the next time.
    struct Pass {
        Engine &engine;
        bool done = false;
        Pass(Engine &engine, NSView *view) : engine(engine) {
            engine.busy = true;
            engine.begin(view);
        }
        ~Pass() {
            if (!done)
                pomlet_layout_reset(engine.solver);
            engine.end();
            engine.busy = false;
        }
    };

    void begin(NSView *view) {
        root = view;
        passGeneration = DarlingLayoutGeneration(root);
        constraints = [[NSMutableArray alloc] init];
        collect(root);
        collectFromAncestors();
        findRelevant();
    }

    void end() {
        if (mode == LayoutMode && [root superview] == nil && [root window] != nil) {
            lastRelevant.swap(relevant);
            relevantGeneration = passGeneration;
        }
        [constraints release];
        constraints = nil;
        root = nil;
        traversal.clear(); guides.clear(); seen.clear(); relevant.clear(); unconstrained.clear();
    }

    Geometry geometry(id item) {
        uintptr_t owner = (uintptr_t)item;
        return {{pomlet_layout_variable(solver, owner, 0)}, {pomlet_layout_variable(solver, owner, 1)},
                {pomlet_layout_variable(solver, owner, 2)}, {pomlet_layout_variable(solver, owner, 3)}};
    }

    double value(Var variable) const { return pomlet_layout_value(solver, variable.id); }

    void collect(NSView *view) {
        seen.insert(view);
        traversal.push_back(view);
        // The intrinsic size constraints stand for inequalities that intrinsic() adds.
        for (NSLayoutConstraint *constraint in [view constraints])
            if (![constraint isKindOfClass:[_NSViewIntrinsicSizeConstraint class]])
                [constraints addObject:constraint];
        NSMutableArray *viewGuides = [NSMutableArray arrayWithArray:[view layoutGuides]];
        NSWindow *window = [view window];
        // The frame view owns the content guide; a pass rooted at the content view still reaches it.
        NSLayoutGuide *contentGuide = [window _contentLayoutGuideIfMade];
        if (contentGuide != nil && ([contentGuide owningView] == view ||
                                    ([window contentView] == view && !seen.count([contentGuide owningView]))))
            [viewGuides addObject:contentGuide];
        if ([view _safeAreaLayoutGuideIfMade] != nil)
            [viewGuides addObject:[view _safeAreaLayoutGuideIfMade]];
        for (NSLayoutGuide *guide in viewGuides) {
            seen.insert(guide);
            guides.push_back(guide);
        }
        for (NSView *child in [view subviews]) collect(child);
    }

    // An ancestor holds the constraints between a subtree's views and a guide it owns,
    // such as the window's content guide; those that only relate items of the subtree take part in its pass.
    void collectFromAncestors() {
        auto inSubtree = [&](id item) { return item == nil || seen.count(item); };
        for (NSView *view = [root superview]; view != nil; view = [view superview])
            for (NSLayoutConstraint *constraint in [view constraints])
                if (![constraint isKindOfClass:[_NSViewIntrinsicSizeConstraint class]] &&
                    inSubtree([constraint firstItem]) && inSubtree([constraint secondItem]))
                    [constraints addObject:constraint];
    }

    // The views whose geometry can matter to the pass: the root, views laid out with
    // constraints, the items of active constraints, the owners of layout guides, and their ancestors, which
    // hold them in place. Any other view only follows its superview by autoresizing, and nothing the pass
    // reads or sets depends on it, so it gets no constraints (a subtree of plain autoresizing views, such as
    // an animation, costs nothing).
    void findRelevant() {
        auto mark = [&](id item) {
            NSView *view = [item isKindOfClass:[NSLayoutGuide class]] ? [item owningView] : item;
            for (; view != nil && seen.count(view) && relevant.insert(view).second && view != root;
                 view = [view superview]) {}
        };
        relevant.insert(root);
        findUnconstrained();
        for (NSView *view : traversal) {
            if (![view translatesAutoresizingMaskIntoConstraints] && !unconstrained.count(view)) mark(view);
        }
        for (NSLayoutGuide *guide : guides) mark(guide);
        for (NSLayoutConstraint *constraint in constraints) {
            if (![constraint isActive]) continue;
            mark([constraint firstItem]);
            mark([constraint secondItem]);
        }
    }

    // QUIRK: a view laid out with constraints that no active constraint refers to and that has no
    // intrinsic size keeps the frame it has; a pass neither moves it nor shrinks it to nothing, so a
    // view that sizes itself, such as a collection view as a scroll view's document view, settles.
    // Not documented. Evidence: inference only (tier 5, awaiting maintainer review): no constraint
    // relates such a view, so there is nothing to solve its frame from; the collapse to an empty frame
    // that Auto Layout users report concerns views with some, but too few, constraints.
    // Test: tests/appkit/CollectionViewUnconstrainedDocument.m
    void findUnconstrained() {
        std::set<id> items;
        for (NSLayoutConstraint *constraint in constraints) {
            if (![constraint isActive]) continue;
            if ([constraint firstItem]) items.insert([constraint firstItem]);
            if ([constraint secondItem]) items.insert([constraint secondItem]);
        }
        for (NSView *view : traversal) {
            if (view == root || [view translatesAutoresizingMaskIntoConstraints] || items.count(view) ||
                [[view window] contentView] == view || !seen.count([view superview]))
                continue;
            NSSize intrinsic = [view _intrinsicMetricsForLayout].size;
            if (intrinsic.width == NSViewNoIntrinsicMetric && intrinsic.height == NSViewNoIntrinsicMetric)
                unconstrained.insert(view);
        }
    }

    // Maps a rectangle in the root's coordinates to the solver's.
    NSRect solverRect(NSRect rect) const {
        if (![root isFlipped])
            rect.origin.y = NSMaxY([root bounds]) - NSMaxY(rect);
        return rect;
    }

    // The edges and sizes layout constraints refer to are those of the view's
    // alignment rectangle: the frame less the alignment insets.
    Expr attribute(id item, NSInteger attr) {
        if (!seen.count(item))
            [NSException raise:NSInvalidArgumentException format:@"Layout item is outside the view tree: %@", item];
        Geometry g = geometry(item);
        bool isGuide = [item isKindOfClass:[NSLayoutGuide class]];
        NSView *view = isGuide ? [(NSLayoutGuide *)item owningView] : (NSView *)item;
        if (attr == NSLayoutAttributeLeading || attr == NSLayoutAttributeTrailing) {
            bool rtl = [view userInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft;
            if (attr == NSLayoutAttributeLeading)
                attr = rtl ? NSLayoutAttributeRight : NSLayoutAttributeLeft;
            else
                attr = rtl ? NSLayoutAttributeLeft : NSLayoutAttributeRight;
        }
        NSEdgeInsets insets = isGuide ? NSEdgeInsetsMake(0, 0, 0, 0) : [view alignmentRectInsets];
        // Insets name the visual sides; y runs downwards in the solver.
        Expr left = g.x + insets.left;
        Expr right = g.x + g.width - insets.right;
        Expr above = g.y + insets.top;
        Expr below = g.y + g.height - insets.bottom;
        switch (attr) {
        case NSLayoutAttributeLeft: return left;
        case NSLayoutAttributeRight: return right;
        case NSLayoutAttributeTop: return above;
        case NSLayoutAttributeBottom: return below;
        case NSLayoutAttributeWidth: return g.width - (insets.left + insets.right);
        case NSLayoutAttributeHeight: return g.height - (insets.top + insets.bottom);
        case NSLayoutAttributeCenterX: return (left + right) * 0.5;
        case NSLayoutAttributeCenterY: return (above + below) * 0.5;
        case NSLayoutAttributeFirstBaseline:
            if (isGuide) break;
            return above + [view firstBaselineOffsetFromTop];
        case NSLayoutAttributeLastBaseline:
            if (isGuide) break;
            return below - [view lastBaselineOffsetFromBottom];
        default:
            break;
        }
        [NSException raise:NSInvalidArgumentException format:@"Unsupported layout attribute: %ld", (long)attr];
        return Expr();
    }

    // Declares a constraint of the pass. `source` is the constraint it stands for, nil for a
    // generated one.
    void add(const Constraint &constraint, NSLayoutConstraint *source = nil) {
        uintptr_t owner = (uintptr_t)(source ? source : generatedOwner);
        uint32_t ordinal = source ? sourceOrdinal : generatedOrdinal++;
        const Expr &e = constraint.expression;
        pomlet_layout_declare(solver, owner, ordinal, e.terms, e.count, e.constant, constraint.relation,
                             constraint.priority);
    }

    void intrinsic(NSView *view, const Geometry &g) {
        NSViewIntrinsicMetrics metrics = [view _intrinsicMetricsForLayout];
        NSSize size = metrics.size;
        NSEdgeInsets insets = [view alignmentRectInsets];
        // The intrinsic size is that of the alignment rectangle.
        Expr dimensions[] = {g.width - (insets.left + insets.right),
                                         g.height - (insets.top + insets.bottom)};
        double values[] = {size.width, size.height};
        for (int axis = 0; axis < 2; ++axis) {
            if (values[axis] == NSViewNoIntrinsicMetric) continue;
            if (!std::isfinite(values[axis]) || values[axis] < 0)
                [NSException raise:NSInvalidArgumentException format:@"Invalid intrinsic size for %@", view];
            double hugging = metrics.hugging[axis];
            double compression = metrics.compression[axis];
            add((dimensions[axis] <= values[axis]) | hugging);
            add((dimensions[axis] >= values[axis]) | compression);
        }
    }

    // One axis of a view whose autoresizing mask is translated into constraints. The low margin,
    // the size and the high margin of the view's frame in its superview are each either fixed or
    // flexible; flexible ones share the superview's remaining extent in proportion to their size
    // when the layout started, as the autoresizing mask documentation describes.
    void autoresizingAxis(Var position, Var extent, Var parentPosition, Var parentExtent, double low, double size,
                          double high,
                          bool lowFlexible, bool sizeFlexible, bool highFlexible) {
        Expr comps[3] = {position - parentPosition, extent,
                                     parentPosition + parentExtent - position - extent};
        double original[3] = {low, size, high};
        bool flexible[3] = {lowFlexible, sizeFlexible, highFlexible};
        if (!lowFlexible && !sizeFlexible && !highFlexible) {
            // Nothing flexible: the view keeps its distance from the low edge and its size.
            add(comps[0] == low);
            add(comps[1] == size);
            return;
        }
        Expr fixedSum;
        double total = 0;
        int flexibleCount = 0;
        for (int i = 0; i < 3; ++i) {
            if (flexible[i]) { total += original[i]; ++flexibleCount; }
            else { add(comps[i] == original[i]); fixedSum = fixedSum + comps[i]; }
        }
        Expr remaining = parentExtent - fixedSum;
        for (int i = 0; i < 3; ++i) {
            if (!flexible[i]) continue;
            double share = total > 0 ? original[i] / total : 1.0 / flexibleCount;
            add(comps[i] == remaining * share);
        }
    }

    void autoresizing(NSView *view, const Geometry &g, NSUInteger mask) {
        NSView *parent = [view superview];
        Geometry p = geometry(parent);
        NSRect frame = [view frame];
        NSRect bounds = [parent bounds];
        double lowX = frame.origin.x - bounds.origin.x;
        autoresizingAxis(g.x, g.width, p.x, p.width, lowX, frame.size.width, bounds.size.width - lowX - frame.size.width,
                         mask & NSViewMinXMargin, mask & NSViewWidthSizable, mask & NSViewMaxXMargin);
        double nearY = frame.origin.y - bounds.origin.y;
        double farY = bounds.size.height - nearY - frame.size.height;
        // The solver's y axis runs downwards; an unflipped superview sees its margins swapped.
        if ([parent isFlipped])
            autoresizingAxis(g.y, g.height, p.y, p.height, nearY, frame.size.height, farY,
                             mask & NSViewMinYMargin, mask & NSViewHeightSizable, mask & NSViewMaxYMargin);
        else
            autoresizingAxis(g.y, g.height, p.y, p.height, farY, frame.size.height, nearY,
                             mask & NSViewMaxYMargin, mask & NSViewHeightSizable, mask & NSViewMinYMargin);
    }

    void build() {
        for (NSView *view : traversal) {
            if (!relevant.count(view)) continue;
            Geometry g = geometry(view);
            generatedOwner = view;
            generatedOrdinal = 0;
            if (view == root) {
                if (mode == FitMode) {
                    add(g.x == 0.0); add(g.y == 0.0);
                    add(g.width >= 0.0); add(g.height >= 0.0);
                    intrinsic(view, g);
                } else {
                    NSRect bounds = [root bounds];
                    // Declared first, so a required constraint that conflicts with the root's
                    // size is the one left out.
                    add(g.x == bounds.origin.x); add(g.y == ([root isFlipped] ? bounds.origin.y : 0.0));
                    add(g.width == bounds.size.width); add(g.height == bounds.size.height);
                }
            } else if (mode == LayoutMode && [[view window] contentView] == view && [view superview] != nil) {
                // The window holds its content view at the content rect even when
                // the view is laid out with constraints, so centring a subview in it moves the subview.
                // Its size gives way, as the root's does, to required constraints of its content.
                // Evidence: observed in a third-party notice window that centres its stack this way.
                // Test: tests/appkit/WindowContentViewConstraints.m
                NSRect frame = solverRect([[view superview] convertRect:[[view window] _contentViewFrame] toView:root]);
                add(g.x == frame.origin.x); add(g.y == frame.origin.y);
                add((g.width == frame.size.width) | almostRequired);
                add((g.height == frame.size.height) | almostRequired);
            } else if (unconstrained.count(view)) {
                autoresizing(view, g, NSViewNotSizable);
            } else if ([view translatesAutoresizingMaskIntoConstraints] && [view superview] &&
                       seen.count([view superview])) {
                autoresizing(view, g, [view autoresizingMask]);
            } else if ([view translatesAutoresizingMaskIntoConstraints]) {
                NSRect frame = solverRect([view convertRect:[view bounds] toView:root]);
                add(g.x == frame.origin.x); add(g.y == frame.origin.y);
                add(g.width == frame.size.width); add(g.height == frame.size.height);
            } else {
                add(g.width >= 0.0); add(g.height >= 0.0);
                intrinsic(view, g);
            }
        }
        for (NSLayoutGuide *guide : guides) {
            Geometry g = geometry(guide);
            generatedOwner = guide;
            generatedOrdinal = 0;
            NSView *owner = [guide owningView];
            if (hasFixedLayoutFrame(guide) && owner != nil) {
                // Held at its current insets from the owning view, so it follows the owner's size
                // while the owner is being fitted; an owner outside the subtree holds it to the root.
                // y runs downwards in the solver.
                NSRect frame = [guide frame];
                if (!seen.count(owner)) {
                    frame = [root convertRect:frame fromView:owner];
                    owner = root;
                }
                Geometry p = geometry(owner);
                NSRect bounds = [owner bounds];
                double left = NSMinX(frame) - NSMinX(bounds), right = NSMaxX(bounds) - NSMaxX(frame);
                double top = [owner isFlipped] ? NSMinY(frame) - NSMinY(bounds) : NSMaxY(bounds) - NSMaxY(frame);
                double bottom = [owner isFlipped] ? NSMaxY(bounds) - NSMaxY(frame) : NSMinY(frame) - NSMinY(bounds);
                add(g.x == p.x + left); add(g.width == p.width - left - right);
                add(g.y == p.y + top); add(g.height == p.height - top - bottom);
                continue;
            }
            add(g.width >= 0.0); add(g.height >= 0.0);
        }
        generatedOwner = nil;
        for (NSLayoutConstraint *constraint in constraints) {
            if (![constraint isActive]) continue;
            double priority = [constraint priority];
            if (!std::isfinite(priority) || priority <= 0 || priority > NSLayoutPriorityRequired)
                [NSException raise:NSInvalidArgumentException format:@"Invalid layout priority: %@", constraint];
            Expr expression = attribute([constraint firstItem], [constraint firstAttribute]);
            if ([constraint secondItem])
                expression = expression - attribute([constraint secondItem], [constraint secondAttribute]) * [constraint multiplier];
            expression = expression - [constraint constant];
            switch ([constraint relation]) {
            case NSLayoutRelationEqual: add((expression == 0.0) | priority, constraint); break;
            case NSLayoutRelationLessThanOrEqual: add((expression <= 0.0) | priority, constraint); break;
            case NSLayoutRelationGreaterThanOrEqual: add((expression >= 0.0) | priority, constraint); break;
            default: [NSException raise:NSInvalidArgumentException format:@"Invalid constraint relation: %@", constraint];
            }
        }
        if (mode == FitMode) {
            Geometry g = geometry(root);
            generatedOwner = root;
            generatedOrdinal = 1000;
            add((g.width == (double)target.width) | targetPriority);
            add((g.height == (double)target.height) | targetPriority);
            // The root's alignment rect does not shrink below empty, so a view
            // with alignment insets fits to at least those insets. Evidence: macOS (Pomlet
            // tests/appkit/NSImageViewSizing.m, f529a9cf3: a framed image view fits to 6 by 6).
            NSEdgeInsets insets = [root alignmentRectInsets];
            add((g.width >= insets.left + insets.right) | (double)(NSLayoutPriorityRequired - 1));
            add((g.height >= insets.top + insets.bottom) | (double)(NSLayoutPriorityRequired - 1));
        }
    }

    // Declares the pass's constraints and solves. When the root's own size conflicts with the
    // required constraints, the solver starts over so that the constraints declared after it give way.
    // Returns false when the solver failed.
    bool solve() {
        for (int attempt = 0; attempt < 2; ++attempt) {
            pomlet_layout_begin(solver);
            build();
            if (!pomlet_layout_solve(solver)) {
                NSLog(@"Layout solver failed; laying out from scratch");
                continue;
            }
            bool rootBroken = false;
            uintptr_t owner;
            uint32_t ordinal;
            for (size_t i = 0; pomlet_layout_broken(solver, i, &owner, &ordinal); ++i)
                rootBroken |= mode == LayoutMode && owner == (uintptr_t)root && ordinal < 4;
            if (rootBroken && attempt == 0) {
                pomlet_layout_reset(solver);
                continue;
            }
            for (size_t i = 0; pomlet_layout_broken(solver, i, &owner, &ordinal); ++i)
                NSLog(@"Unable to simultaneously satisfy constraints. Will attempt to recover by breaking constraint %@",
                      ordinal == sourceOrdinal ? [(NSLayoutConstraint *)owner description] : @"(a view frame)");
            return true;
        }
        return false;
    }

    void applyResults(NSView *only) {
        // Convert every result before changing any ancestor frame.
        std::vector<std::pair<NSView *, NSRect>> frames;
        for (NSView *view : traversal) {
            if (view == root || [view translatesAutoresizingMaskIntoConstraints] || unconstrained.count(view)) continue;
            if (only != nil && view != only) continue;
            Geometry g = geometry(view);
            NSView *parent = [view superview];
            Geometry p = geometry(parent);
            NSRect relative = NSMakeRect(value(g.x) - value(p.x), value(g.y) - value(p.y), value(g.width), value(g.height));
            if (![parent isFlipped])
                relative.origin.y = value(p.height) - relative.origin.y - relative.size.height;
            relative.origin.x += [parent bounds].origin.x;
            relative.origin.y += [parent bounds].origin.y;
            frames.push_back(std::make_pair(view, relative));
        }
        NSMutableArray *keep = [NSMutableArray arrayWithCapacity:frames.size()];
        for (auto &entry : frames) [keep addObject:entry.first];
        for (auto &entry : frames) {
            // A view is told only about a frame that changes. A view that rebuilds its
            // subviews whenever its frame is set changes the tree, which lays the window out again on the next
            // display cycle; setting the same frames again kept an idle window busy forever.
            // Test: tests/appkit-layout-unchanged-frames.m
            if (NSEqualRects([entry.first frame], entry.second)) continue;
            // The frames set here are the result of this pass, not new input to the next one.
            NSView *previous = viewBeingPlaced;
            viewBeingPlaced = entry.first;
            @try {
                [entry.first setFrame:entry.second];
            } @finally {
                viewBeingPlaced = previous;
            }
        }
        for (NSLayoutGuide *guide : guides) {
            NSView *owner = [guide owningView];
            if (owner == nil || !seen.count(owner) || only != nil) continue;
            Geometry g = geometry(guide), p = geometry(owner);
            NSRect relative = NSMakeRect(value(g.x) - value(p.x), value(g.y) - value(p.y), value(g.width), value(g.height));
            if (![owner isFlipped])
                relative.origin.y = value(p.height) - relative.origin.y - relative.size.height;
            [guide setFrame:relative];
        }
    }
};
}

@interface _NSViewLayoutEngines : NSObject {
@public
    Engine *layout;
    Engine *fit;
    uint64_t generations[2];
}
@end

@implementation _NSViewLayoutEngines
- (void) dealloc {
    delete layout;
    delete fit;
    [super dealloc];
}
@end

static char layoutEnginesKey;

static _NSViewLayoutEngines *layoutEngines(NSView *view, bool create) {
    _NSViewLayoutEngines *engines = objc_getAssociatedObject(view, &layoutEnginesKey);
    if (engines == nil && create) {
        engines = [[_NSViewLayoutEngines alloc] init];
        objc_setAssociatedObject(view, &layoutEnginesKey, engines, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [engines release];
    }
    return engines;
}

// The view's engine of the given kind, or a temporary one (deleted by the caller) when the
// persistent one is in the middle of a pass further up the stack.
static Engine *engineFor(NSView *view, Engine::Mode mode, bool *temporary) {
    _NSViewLayoutEngines *engines = layoutEngines(view, true);
    Engine *&engine = mode == Engine::LayoutMode ? engines->layout : engines->fit;
    if (engine == nullptr)
        engine = new Engine(mode);
    *temporary = engine->busy;
    return engine->busy ? new Engine(mode) : engine;
}

uint64_t DarlingLayoutLastGeneration(NSView *root, DarlingLayoutKind kind) {
    _NSViewLayoutEngines *engines = layoutEngines(root, false);
    return engines ? engines->generations[kind] : 0;
}

void DarlingLayoutSetLastGeneration(NSView *root, DarlingLayoutKind kind, uint64_t generation) {
    layoutEngines(root, true)->generations[kind] = generation;
}

NSSize DarlingLayoutFittingSize(NSView *root) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::FitMode, &temporary);
    NSSize result = NSZeroSize;
    engine->fit(root, NSZeroSize, NSLayoutPriorityFittingSizeCompression, false, &result);
    if (temporary) delete engine;
    return result;
}

BOOL DarlingLayoutPlacementMatters(NSView *view) {
    if ([view window] == nil)
        return YES;
    NSView *top = view;
    while ([top superview] != nil)
        top = [top superview];
    _NSViewLayoutEngines *engines = layoutEngines(top, false);
    if (engines == nil || engines->layout == nullptr)
        return YES;
    return engines->layout->placementMatters(view, DarlingLayoutGeneration(top));
}

void DarlingLayoutSubtree(NSView *root) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::LayoutMode, &temporary);
    engine->layout(root);
    if (temporary) delete engine;
}

void DarlingLayoutPlaceInSuperview(NSView *view) {
    if ([view superview] == nil || [view translatesAutoresizingMaskIntoConstraints])
        return;
    // Ancestors laid out with constraints may not have been laid out yet; their frames
    // then come from the constraints too, so the pass starts above them.
    NSView *root = [view superview];
    while (![root translatesAutoresizingMaskIntoConstraints] && [root superview] != nil)
        root = [root superview];
    bool temporary;
    Engine *engine = engineFor(root, Engine::LayoutMode, &temporary);
    engine->layout(root, view);
    if (temporary) delete engine;
}

NSSize DarlingLayoutPreferredSize(NSView *root, NSSize currentSize) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::FitMode, &temporary);
    NSSize result = currentSize;
    if (!engine->fit(root, currentSize, NSLayoutPriorityWindowSizeStayPut, true, &result))
        result = currentSize;
    if (temporary) delete engine;
    return result;
}

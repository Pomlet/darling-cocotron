#import "DarlingLayout.h"
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSLayoutGuide.h>
#import <AppKit/NSWindow.h>
#import "NSViewLayoutInternal.h"
#import "NSViewIntrinsicSize.h"
#import <Foundation/NSException.h>
#import <objc/runtime.h>
#import <CoreFoundation/CoreFoundation.h>
#include "third_party/kiwi/kiwi.h"
#include <map>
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
// A window's display cycle is laying out views it draws right after.
bool displayCycle = false;

struct Geometry { kiwi::Variable x, y, width, height; };

// Identifies a required constraint from one pass to the next: the NSLayoutConstraint it stands
// for, or the item a generated constraint (frame, autoresizing, size floor) belongs to and its
// place among that item's generated constraints.
struct Key {
    void *owner;
    int ordinal;
    bool operator<(const Key &other) const {
        return owner != other.owner ? owner < other.owner : ordinal < other.ordinal;
    }
};

// kiwi reduces expressions to one term per variable, ordered by variable, so equal constraints
// have equal term lists.
bool sameConstraint(const kiwi::Constraint &a, const kiwi::Constraint &b) {
    if (a.op() != b.op() || a.strength() != b.strength())
        return false;
    const kiwi::Expression &first = a.expression(), &second = b.expression();
    if (first.constant() != second.constant() || first.terms().size() != second.terms().size())
        return false;
    for (size_t i = 0; i < first.terms().size(); ++i) {
        const kiwi::Term &one = first.terms()[i], &other = second.terms()[i];
        if (!one.variable().equals(other.variable()) || one.coefficient() != other.coefficient())
            return false;
    }
    return true;
}

// The root's size follows its bounds through edit variables; they are as strong as an optional
// constraint can be, so only a required constraint can move the root, and a pass that sees the root
// moved knows the required constraints conflict with its frame.
const double rootSizeStrength = kiwi::strength::create(999.0, 1000.0, 1000.0);

// Whether an optional constraint is met by the solver's current values.
bool satisfied(const kiwi::Constraint &constraint) {
    double residual = constraint.expression().value();
    return kiwi::impl::nearZero(residual) ||
        (constraint.op() == kiwi::OP_LE && residual < 0) ||
        (constraint.op() == kiwi::OP_GE && residual > 0);
}

// A constraint solver for one view's subtree that is kept from one pass to the next. Each pass
// derives all constraints from the views again, but only the ones that changed are removed from
// and added to the solver, and the root's size is suggested to its edit variables.
//
// Optional constraints are meant to be met by priority: a lower priority never at the expense of
// a higher one. The kept solver weighs them by their priority instead, which gives the same
// result whenever it leaves only constraints of the lowest priority unmet (every higher priority
// is then met completely, and the lowest one is unmet as little as possible). Otherwise the pass
// is solved again from scratch one priority after the other, in a second solver. When both give
// the same layout, the kept solver is trusted while the same constraints stay unmet by the same
// amounts, and checked again from time to time: a layout with a higher priority that can never be
// met (common) then does not pay for a solve from scratch on every pass.
//
// The vertical axis runs downwards from the root's top edge whatever the root's flippedness,
// so that a change of the root's height leaves the constraints of its subtree as they are.
class Engine {
public:
    enum Mode { LayoutMode, FitMode };

    explicit Engine(Mode mode) : mode(mode) {}

    bool busy = false;

    // Whether a move of the view, in the tree of the window whose root this engine
    // lays out, can change a layout result. It cannot when the last pass found that the view's geometry
    // does not matter (see findRelevant) and nothing changed since, as every change of what makes a
    // view relevant (constraints, layout flags, guides, the view tree) advances the generation.
    bool placementMatters(NSView *view, uint64_t generation) const {
        return generation != relevantGeneration || lastRelevant.count(view) != 0;
    }

    // A layout was drawn unchecked and waits for the next pass to check it.
    bool verificationPending() const { return verificationDeferred; }

    // Solves with the root held at its bounds and sets the frames of the views laid out with
    // constraints, and of layout guides.
    void layout(NSView *view) {
        Pass pass(*this, view);
        if ([constraints count] == 0) { pass.done = true; return; }
        solve();
        applyResults();
        pass.done = true;
    }

    // The root's size when it is pulled towards target at the given priority instead of being
    // held at its bounds. No view is changed. Returns false when the subtree has no constraints
    // and onlyWithConstraints is set.
    bool fit(NSView *view, NSSize target, double priority, bool onlyWithConstraints, NSSize *result) {
        Pass pass(*this, view);
        if (onlyWithConstraints && [constraints count] == 0) { pass.done = true; return false; }
        this->target = target;
        targetPriority = priority;
        solve();
        Geometry &g = geometry.at(root);
        *result = NSMakeSize(g.width.value(), g.height.value());
        pass.done = true;
        return true;
    }

private:
    Mode mode;
    kiwi::Solver solver;       // kept from pass to pass, optional constraints weighed by priority
    kiwi::Solver scratch;      // made again for each solve from scratch, by priority
    // The views and layout guides of the subtree, each a rectangle in the solver's coordinates.
    std::map<id, Geometry> geometry;
    // The constraints in the solver.
    std::map<Key, kiwi::Constraint> installed;
    int passesFromScratch = 0; // after a pass that needed it, the next ones start from scratch
    bool editing = false;     // the root's size edit variables are in the solver
    bool stale = false;       // the kept solver was left in an unknown state
    bool conflicted = false;  // the last pass had to break a required constraint
    size_t retired = 0;       // items dropped since the solver was made
    // The higher-priority constraints the kept solver left unmet, and by how much, when its layout
    // was last found to be the one by priority; empty when it was not.
    std::vector<std::pair<Key, double>> verifiedUnmet;
    int passesSinceVerified = 0;
    // The layout was drawn by priority weights before being checked against the one by priority;
    // the next pass checks it.
    bool verificationDeferred = false;
    // The relevant views of the last pass over a window's whole tree, and the generation it was made at.
    std::set<NSView *> lastRelevant;
    uint64_t relevantGeneration = 0;

    struct Item { Key key; kiwi::Constraint constraint; NSLayoutConstraint *source; };
    // The last solve from scratch: the constraints it was given, in order, and the values it found.
    // A pass that gives the same constraints gets the same values without solving.
    struct FromScratch {
        bool valid = false;
        std::vector<Item> required, soft;
        std::vector<kiwi::Constraint> rootSize;
        std::vector<std::pair<kiwi::Variable, double>> values;
        bool conflicted = false;
    } lastFromScratch;

    // Per pass.
    NSView *root = nil;
    std::vector<NSView *> traversal;
    std::vector<NSLayoutGuide *> guides;
    std::set<id> seen;
    std::set<NSView *> relevant;
    uint64_t passGeneration = 0;
    NSMutableArray *constraints = nil;
    std::vector<Item> required, soft;
    std::vector<kiwi::Constraint> rootSize;
    std::map<double, std::vector<kiwi::Constraint>, std::greater<double>> optional;
    id generatedOwner = nil;
    int generatedOrdinal = 0;
    NSSize target = NSZeroSize;
    double targetPriority = 0;

    // Sets up and tears down one pass. A pass that ends with an exception leaves the solver in an
    // unknown state, so it is made again from scratch the next time.
    struct Pass {
        Engine &engine;
        bool done = false;
        Pass(Engine &engine, NSView *view) : engine(engine) {
            engine.busy = true;
            engine.begin(view);
        }
        ~Pass() {
            if (!done)
                engine.reset();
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
        // Items that left the subtree take nothing in the solver any more: every constraint that
        // mentions them was derived from the subtree, and has been removed.
        for (auto entry = geometry.begin(); entry != geometry.end();) {
            if (seen.count(entry->first)) { ++entry; continue; }
            entry = geometry.erase(entry);
            ++retired;
        }
        if (mode == LayoutMode && [root superview] == nil && [root window] != nil) {
            lastRelevant.swap(relevant);
            relevantGeneration = passGeneration;
        }
        [constraints release];
        constraints = nil;
        root = nil;
        traversal.clear(); guides.clear(); seen.clear(); relevant.clear();
        required.clear(); soft.clear(); rootSize.clear(); optional.clear();
    }

    void reset() {
        solver.reset();
        installed.clear();
        editing = false;
        stale = false;
    }

    void collect(NSView *view) {
        geometry.emplace(view, Geometry());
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
            geometry.emplace(guide, Geometry());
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
        for (NSView *view : traversal) {
            if (![view translatesAutoresizingMaskIntoConstraints]) mark(view);
        }
        for (NSLayoutGuide *guide : guides) mark(guide);
        for (NSLayoutConstraint *constraint in constraints) {
            if (![constraint isActive]) continue;
            mark([constraint firstItem]);
            mark([constraint secondItem]);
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
    kiwi::Expression attribute(id item, NSInteger attr) {
        auto found = geometry.find(item);
        if (found == geometry.end() || !seen.count(item))
            [NSException raise:NSInvalidArgumentException format:@"Layout item is outside the view tree: %@", item];
        Geometry &g = found->second;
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
        kiwi::Expression left = g.x + insets.left;
        kiwi::Expression right = g.x + g.width - insets.right;
        kiwi::Expression above = g.y + insets.top;
        kiwi::Expression below = g.y + g.height - insets.bottom;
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
        return kiwi::Expression();
    }

    // Records a constraint of the pass; an optional one has its priority as strength. `source`
    // is the constraint it stands for, nil for a generated one.
    void add(const kiwi::Constraint &constraint, NSLayoutConstraint *source = nil) {
        Key key = source ? Key{source, 0} : Key{generatedOwner, generatedOrdinal++};
        if (constraint.strength() == kiwi::strength::required) {
            required.push_back(Item{key, constraint, source});
        } else {
            optional[constraint.strength()].push_back(constraint);
            soft.push_back(Item{key, constraint, source});
        }
    }

    void intrinsic(NSView *view, Geometry &g) {
        NSViewIntrinsicMetrics metrics = [view _intrinsicMetricsForLayout];
        NSSize size = metrics.size;
        NSEdgeInsets insets = [view alignmentRectInsets];
        // The intrinsic size is that of the alignment rectangle.
        kiwi::Expression dimensions[] = {g.width - (insets.left + insets.right),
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
    void autoresizingAxis(kiwi::Variable &position, kiwi::Variable &extent, kiwi::Variable &parentPosition,
                          kiwi::Variable &parentExtent, double low, double size, double high,
                          bool lowFlexible, bool sizeFlexible, bool highFlexible) {
        kiwi::Expression comps[3] = {position - parentPosition, kiwi::Expression(extent),
                                     parentPosition + parentExtent - position - extent};
        double original[3] = {low, size, high};
        bool flexible[3] = {lowFlexible, sizeFlexible, highFlexible};
        if (!lowFlexible && !sizeFlexible && !highFlexible) {
            // Nothing flexible: the view keeps its distance from the low edge and its size.
            add(comps[0] == low);
            add(comps[1] == size);
            return;
        }
        kiwi::Expression fixedSum;
        double total = 0;
        int flexibleCount = 0;
        for (int i = 0; i < 3; ++i) {
            if (flexible[i]) { total += original[i]; ++flexibleCount; }
            else { add(comps[i] == original[i]); fixedSum = fixedSum + comps[i]; }
        }
        kiwi::Expression remaining = parentExtent - fixedSum;
        for (int i = 0; i < 3; ++i) {
            if (!flexible[i]) continue;
            double share = total > 0 ? original[i] / total : 1.0 / flexibleCount;
            add(comps[i] == remaining * share);
        }
    }

    void autoresizing(NSView *view, Geometry &g) {
        NSView *parent = [view superview];
        Geometry &p = geometry.at(parent);
        NSRect frame = [view frame];
        NSRect bounds = [parent bounds];
        NSUInteger mask = [view autoresizingMask];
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
            Geometry &g = geometry.at(view);
            generatedOwner = view;
            generatedOrdinal = 0;
            if (view == root) {
                if (mode == FitMode) {
                    add(g.x == 0.0); add(g.y == 0.0);
                    add(g.width >= 0.0); add(g.height >= 0.0);
                    intrinsic(view, g);
                } else {
                    NSRect bounds = [root bounds];
                    add(g.x == bounds.origin.x); add(g.y == ([root isFlipped] ? bounds.origin.y : 0.0));
                    rootSize.push_back(g.width == bounds.size.width);
                    rootSize.push_back(g.height == bounds.size.height);
                }
            } else if (mode == LayoutMode && [[view window] contentView] == view && [view superview] != nil) {
                // The window holds its content view at the content rect even when
                // the view is laid out with constraints, so centring a subview in it moves the subview.
                // Its size gives way, as the root's does, to required constraints of its content.
                // Evidence: Microsoft AutoUpdate's notice window centres its stack this way.
                // Test: tests/appkit/WindowContentViewConstraints.m
                NSRect frame = solverRect([[view superview] convertRect:[[view window] _contentViewFrame] toView:root]);
                add(g.x == frame.origin.x); add(g.y == frame.origin.y);
                add((g.width == frame.size.width) | rootSizeStrength);
                add((g.height == frame.size.height) | rootSizeStrength);
            } else if ([view translatesAutoresizingMaskIntoConstraints] && [view superview] &&
                       seen.count([view superview])) {
                autoresizing(view, g);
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
            Geometry &g = geometry.at(guide);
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
                Geometry &p = geometry.at(owner);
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
            double strength = priority == NSLayoutPriorityRequired ? kiwi::strength::required : priority;
            kiwi::Expression expression = attribute([constraint firstItem], [constraint firstAttribute]);
            if ([constraint secondItem])
                expression = expression - attribute([constraint secondItem], [constraint secondAttribute]) * [constraint multiplier];
            expression = expression - [constraint constant];
            switch ([constraint relation]) {
            case NSLayoutRelationEqual: add((expression == 0.0) | strength, constraint); break;
            case NSLayoutRelationLessThanOrEqual: add((expression <= 0.0) | strength, constraint); break;
            case NSLayoutRelationGreaterThanOrEqual: add((expression >= 0.0) | strength, constraint); break;
            default: [NSException raise:NSInvalidArgumentException format:@"Invalid constraint relation: %@", constraint];
            }
        }
        if (mode == FitMode) {
            Geometry &g = geometry.at(root);
            generatedOwner = root;
            generatedOrdinal = 1000;
            add((g.width == (double)target.width) | targetPriority);
            add((g.height == (double)target.height) | targetPriority);
            // The root's alignment rect does not shrink below empty, so a view
            // with alignment insets fits to at least those insets. Evidence: macOS (Oriel
            // tests/appkit/NSImageViewSizing.m, f529a9cf3: a framed image view fits to 6 by 6).
            NSEdgeInsets insets = [root alignmentRectInsets];
            add((g.width >= insets.left + insets.right) | (double)(NSLayoutPriorityRequired - 1));
            add((g.height >= insets.top + insets.bottom) | (double)(NSLayoutPriorityRequired - 1));
        }
    }

    void solve() {
        bool deferred = verificationDeferred;
        verificationDeferred = false;
        build();
        if (reuseFromScratch()) return;
        // A conflict is resolved by the full rebuild, which breaks the constraints that come
        // last, as long as the conflict lasts.
        if (conflicted || passesFromScratch > 0) {
            if (passesFromScratch > 0) --passesFromScratch;
            solveFromScratch();
            return;
        }
        switch (solveIncrementally()) {
        case Solved:
            return;
        case Failed:
            solveFromScratch();
            return;
        case HigherPriorityUnmet:
            break;
        }
        std::vector<std::pair<Key, double>> unmet = higherPriorityUnmet();
        if (!verifiedUnmet.empty() && ++passesSinceVerified < 64 && sameUnmet(unmet, verifiedUnmet))
            return;
        // A layout about to be drawn shows the weighted one at once; checking it, which solves
        // from scratch, waits for the next pass, which corrects it when it differs.
        if (mode == LayoutMode && displayCycle && !deferred) {
            verificationDeferred = true;
            return;
        }
        std::vector<double> weighted = values();
        solveFromScratch();
        verifiedUnmet.clear();
        passesSinceVerified = 0;
        if (!conflicted && sameValues(weighted, values()))
            verifiedUnmet = std::move(unmet);
        else
            passesFromScratch = 8;
    }

    enum Outcome { Solved, HigherPriorityUnmet, Failed };

    // Brings the kept solver's constraints and root size up to date with this pass's and solves.
    // Fails when the required constraints conflict (the solver is then made again) or move the root.
    Outcome solveIncrementally() {
        // Variables of dropped items stay in the solver; make it again once they add up.
        if (stale || retired > 256 + geometry.size()) {
            reset();
            retired = 0;
        }
        std::map<Key, const kiwi::Constraint *> wanted;
        for (const Item &item : required) wanted.emplace(item.key, &item.constraint);
        for (const Item &item : soft) wanted.emplace(item.key, &item.constraint);
        for (auto entry = installed.begin(); entry != installed.end();) {
            auto found = wanted.find(entry->first);
            if (found != wanted.end() && sameConstraint(*found->second, entry->second)) {
                ++entry;
                continue;
            }
            solver.removeConstraint(entry->second);
            entry = installed.erase(entry);
        }
        try {
            for (const std::vector<Item> *items : {&required, &soft}) {
                for (const Item &item : *items) {
                    if (installed.count(item.key)) continue;
                    solver.addConstraint(item.constraint);
                    installed.emplace(item.key, item.constraint);
                }
            }
        } catch (const kiwi::UnsatisfiableConstraint &) {
            stale = true;
            return Failed;
        }
        if (mode == LayoutMode) {
            Geometry &g = geometry.at(root);
            if (!editing) {
                solver.addEditVariable(g.width, rootSizeStrength);
                solver.addEditVariable(g.height, rootSizeStrength);
                editing = true;
            }
            NSSize size = [root bounds].size;
            solver.suggestValue(g.width, size.width);
            solver.suggestValue(g.height, size.height);
        }
        solver.updateVariables();
        if (mode == LayoutMode) {
            Geometry &g = geometry.at(root);
            NSSize size = [root bounds].size;
            if (!near(g.width.value(), size.width) || !near(g.height.value(), size.height))
                return Failed;
        }
        return higherPriorityUnmet().empty() ? Solved : HigherPriorityUnmet;
    }

    static bool near(double a, double b) {
        return std::fabs(a - b) <= 1e-6 * std::fmax(1.0, std::fmax(std::fabs(a), std::fabs(b)));
    }

    // The optional constraints above the lowest priority of the pass that the current values leave
    // unmet, with their residuals.
    std::vector<std::pair<Key, double>> higherPriorityUnmet() {
        std::vector<std::pair<Key, double>> unmet;
        if (optional.empty()) return unmet;
        double lowest = optional.rbegin()->first;
        for (const Item &item : soft) {
            if (item.constraint.strength() != lowest && !satisfied(item.constraint))
                unmet.emplace_back(item.key, item.constraint.expression().value());
        }
        return unmet;
    }

    static bool sameUnmet(const std::vector<std::pair<Key, double>> &a, const std::vector<std::pair<Key, double>> &b) {
        if (a.size() != b.size()) return false;
        for (size_t i = 0; i < a.size(); ++i) {
            if (a[i].first < b[i].first || b[i].first < a[i].first || !near(a[i].second, b[i].second))
                return false;
        }
        return true;
    }

    // The values the pass yields: every frame when laying out, the root's size when fitting.
    std::vector<double> values() {
        std::vector<double> result;
        if (mode == FitMode) {
            Geometry &g = geometry.at(root);
            return {g.width.value(), g.height.value()};
        }
        result.reserve(geometry.size() * 4);
        for (const auto &entry : geometry) {
            const Geometry &g = entry.second;
            for (const kiwi::Variable *v : {&g.x, &g.y, &g.width, &g.height}) result.push_back(v->value());
        }
        return result;
    }

    static bool sameValues(const std::vector<double> &a, const std::vector<double> &b) {
        if (a.size() != b.size()) return false;
        for (size_t i = 0; i < a.size(); ++i) {
            if (!near(a[i], b[i])) return false;
        }
        return true;
    }

    // Adds every constraint to an empty solver in order. A required constraint that conflicts
    // with the ones added before it is broken: the layout goes on without it and the conflict is
    // logged, rather than the whole layout being abandoned.
    void solveFromScratch() {
        scratch.reset();
        conflicted = false;
        auto addRequired = [&](const kiwi::Constraint &constraint, NSLayoutConstraint *source) {
            try {
                scratch.addConstraint(constraint);
            } catch (const kiwi::UnsatisfiableConstraint &) {
                conflicted = true;
                NSLog(@"Unable to simultaneously satisfy constraints. Will attempt to recover by breaking constraint %@",
                      source ? [source description] : @"(a view frame)");
            }
        };
        for (const kiwi::Constraint &constraint : rootSize)
            addRequired(constraint, nil);
        for (const Item &item : required)
            addRequired(item.constraint, item.source);
        solvePriorities();
        scratch.reset();
        FromScratch &last = lastFromScratch;
        last.valid = true;
        last.required = required;
        last.soft = soft;
        last.rootSize = rootSize;
        last.conflicted = conflicted;
        last.values.clear();
        for (const auto &entry : geometry) {
            const Geometry &g = entry.second;
            for (const kiwi::Variable *v : {&g.x, &g.y, &g.width, &g.height}) last.values.emplace_back(*v, v->value());
        }
    }

    bool reuseFromScratch() {
        FromScratch &last = lastFromScratch;
        if (!last.valid || !sameItems(required, last.required) || !sameItems(soft, last.soft) ||
            !sameConstraints(rootSize, last.rootSize))
            return false;
        for (auto &entry : last.values) entry.first.setValue(entry.second);
        conflicted = last.conflicted;
        return true;
    }

    static bool sameItems(const std::vector<Item> &a, const std::vector<Item> &b) {
        if (a.size() != b.size()) return false;
        for (size_t i = 0; i < a.size(); ++i) {
            if (a[i].key < b[i].key || b[i].key < a[i].key || !sameConstraint(a[i].constraint, b[i].constraint))
                return false;
        }
        return true;
    }

    static bool sameConstraints(const std::vector<kiwi::Constraint> &a, const std::vector<kiwi::Constraint> &b) {
        if (a.size() != b.size()) return false;
        for (size_t i = 0; i < a.size(); ++i) {
            if (!sameConstraint(a[i], b[i])) return false;
        }
        return true;
    }

    // Solves the optional constraints from the highest priority down. Each priority is solved
    // with the higher ones fixed at what they reached: satisfied ones become required, and
    // unsatisfied ones keep the residual they were left with.
    void solvePriorities() {
        for (auto &tier : optional) {
            std::vector<kiwi::Constraint> soft, frozen;
            soft.reserve(tier.second.size());
            frozen.reserve(tier.second.size());
            for (const auto &constraint : tier.second) {
                soft.push_back(constraint | 1.0);
                scratch.addConstraint(soft.back());
            }
            scratch.updateVariables();
            for (const auto &constraint : tier.second) {
                if (satisfied(constraint))
                    frozen.push_back(constraint | kiwi::strength::required);
                else
                    frozen.push_back(constraint.expression() == constraint.expression().value());
            }
            for (const auto &constraint : soft) scratch.removeConstraint(constraint);
            for (const auto &constraint : frozen) scratch.addConstraint(constraint);
        }
        scratch.updateVariables();
    }

    void applyResults() {
        // Convert every result before changing any ancestor frame.
        std::vector<std::pair<NSView *, NSRect>> frames;
        for (NSView *view : traversal) {
            if (view == root || [view translatesAutoresizingMaskIntoConstraints]) continue;
            Geometry &g = geometry.at(view);
            NSView *parent = [view superview];
            Geometry &p = geometry.at(parent);
            NSRect relative = NSMakeRect(g.x.value() - p.x.value(), g.y.value() - p.y.value(),
                                         g.width.value(), g.height.value());
            if (![parent isFlipped])
                relative.origin.y = p.height.value() - relative.origin.y - relative.size.height;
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
            if (owner == nil || !seen.count(owner)) continue;
            Geometry &g = geometry.at(guide), &p = geometry.at(owner);
            NSRect relative = NSMakeRect(g.x.value() - p.x.value(), g.y.value() - p.y.value(), g.width.value(), g.height.value());
            if (![owner isFlipped])
                relative.origin.y = p.height.value() - relative.origin.y - relative.size.height;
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
    try { engine->fit(root, NSZeroSize, NSLayoutPriorityFittingSizeCompression, false, &result); }
    catch (const std::exception &error) {
        NSLog(@"Unable to simultaneously satisfy constraints: %s", error.what());
        result = NSZeroSize;
    }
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
    try { engine->layout(root); }
    catch (const std::exception &error) {
        NSLog(@"Unable to simultaneously satisfy constraints: %s", error.what());
    }
    // The check of a layout drawn unchecked runs once it is on screen.
    if (!temporary && engine->verificationPending()) {
        CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{ [root setNeedsLayout:YES]; });
        CFRunLoopWakeUp(CFRunLoopGetMain());
    }
    if (temporary) delete engine;
}

void DarlingLayoutSetDisplayCycle(BOOL active) {
    displayCycle = active;
}

NSSize DarlingLayoutPreferredSize(NSView *root, NSSize currentSize) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::FitMode, &temporary);
    NSSize result = currentSize;
    try {
        if (!engine->fit(root, currentSize, NSLayoutPriorityWindowSizeStayPut, true, &result))
            result = currentSize;
    } catch (const std::exception &error) {
        // The layout pass that follows reports the unsatisfiable constraints.
        result = currentSize;
    }
    if (temporary) delete engine;
    return result;
}

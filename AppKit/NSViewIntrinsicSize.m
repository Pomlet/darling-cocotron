// A view that is laid out with constraints keeps the intrinsic size of its last constraint
// update as two NSContentSizeLayoutConstraints in -constraints; the solver reads them until the next update.
// Evidence: macOS (Pomlet tests/appkit/IntrinsicSizeCache.m, 3640fa931).
#import "NSViewIntrinsicSize.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSException.h>
#import <objc/runtime.h>
#include <math.h>

static char intrinsicPairKey;

@interface NSView (NSViewIntrinsicLayoutSize)
- (NSSize) _intrinsicContentSizeForLayout;
@end

@implementation _NSViewIntrinsicSizeConstraint {
    id _view;
    NSLayoutPriority _hugging;
    NSLayoutPriority _compression;
}

+ (instancetype) constraintWithView: (NSView *) view
                               axis: (unsigned) axis
                             metric: (CGFloat) metric
                            hugging: (NSLayoutPriority) hugging
                        compression: (NSLayoutPriority) compression
{
    _NSViewIntrinsicSizeConstraint *constraint =
            [self constraintWithItem: view
                           attribute: axis ? NSLayoutAttributeHeight : NSLayoutAttributeWidth
                           relatedBy: NSLayoutRelationEqual
                              toItem: nil
                           attribute: NSLayoutAttributeNotAnAttribute
                          multiplier: 1
                            constant: metric];

    // The view owns its constraints, so its intrinsic size constraints refer to it weakly.
    objc_storeWeak(&constraint->_view, view);
    constraint->_hugging = hugging;
    constraint->_compression = compression;
    [constraint setShouldBeArchived: NO];
    return constraint;
}

- (void) dealloc {
    objc_storeWeak(&_view, nil);
    [super dealloc];
}

- (id) firstItem {
    return objc_loadWeak(&_view);
}

- (NSLayoutPriority) hugging {
    return _hugging;
}

- (NSLayoutPriority) compression {
    return _compression;
}

@end

static NSViewIntrinsicMetrics freshMetrics(NSView *view) {
    NSViewIntrinsicMetrics result;

    result.size = [view _intrinsicContentSizeForLayout];
    for (unsigned axis = 0; axis != 2; ++axis) {
        result.hugging[axis] = [view contentHuggingPriorityForOrientation: axis];
        result.compression[axis] = [view contentCompressionResistancePriorityForOrientation: axis];
    }
    return result;
}

static BOOL hasMetric(CGFloat metric) {
    return isfinite(metric) && metric >= 0;
}

@implementation NSView (NSViewIntrinsicSize)

- (NSViewIntrinsicMetrics) _intrinsicMetricsForLayout {
    if ([self translatesAutoresizingMaskIntoConstraints])
        return freshMetrics(self);

    NSArray *pair = objc_getAssociatedObject(self, &intrinsicPairKey);

    if (pair == nil) {
        // The update that makes the snapshot has not run yet.
        if ([self needsUpdateConstraints])
            return freshMetrics(self);
        [NSException raise: NSInternalInconsistencyException
                    format: @"%@ has no intrinsic size snapshot; -updateConstraints must call super",
                            NSStringFromClass([self class])];
    }

    NSViewIntrinsicMetrics result;
    CGFloat metrics[2];

    for (unsigned axis = 0; axis != 2; ++axis) {
        _NSViewIntrinsicSizeConstraint *constraint = [pair objectAtIndex: axis];
        CGFloat metric = [constraint constant];

        // An invalid metric still reaches the solver's validation; a removed valid one no longer applies.
        BOOL installed = [constraint isActive] && [[self constraints] indexOfObjectIdenticalTo: constraint] != NSNotFound;
        metrics[axis] = !isfinite(metric) || installed ? metric : NSViewNoIntrinsicMetric;
        result.hugging[axis] = [constraint hugging];
        result.compression[axis] = [constraint compression];
    }
    result.size = NSMakeSize(metrics[0], metrics[1]);
    return result;
}

// An axis keeps its constraint while its priorities and whether it has a metric stay the same; only the
// constant follows the new metric then, and a constraint the client removed stays removed.
- (void) _updateIntrinsicSizeConstraints {
    if ([self translatesAutoresizingMaskIntoConstraints])
        return;

    NSViewIntrinsicMetrics fresh = freshMetrics(self);
    CGFloat metrics[2] = {fresh.size.width, fresh.size.height};
    NSArray *previous = [[objc_getAssociatedObject(self, &intrinsicPairKey) retain] autorelease];
    NSMutableArray *pair = [NSMutableArray arrayWithCapacity: 2];

    for (unsigned axis = 0; axis != 2; ++axis) {
        _NSViewIntrinsicSizeConstraint *old = previous ? [previous objectAtIndex: axis] : nil;
        BOOL replace = old == nil || [old hugging] != fresh.hugging[axis] ||
                       [old compression] != fresh.compression[axis] ||
                       hasMetric([old constant]) != hasMetric(metrics[axis]);

        if (!replace) {
            [old setConstant: metrics[axis]];
            [pair addObject: old];
            continue;
        }

        [old setActive: NO];
        _NSViewIntrinsicSizeConstraint *constraint =
                [_NSViewIntrinsicSizeConstraint constraintWithView: self
                                                              axis: axis
                                                            metric: metrics[axis]
                                                           hugging: fresh.hugging[axis]
                                                       compression: fresh.compression[axis]];
        [pair addObject: constraint];
        if (hasMetric(metrics[axis]))
            [self addConstraint: constraint];
    }
    objc_setAssociatedObject(self, &intrinsicPairKey, pair, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void) _discardIntrinsicSizeConstraints {
    NSArray *pair = [[objc_getAssociatedObject(self, &intrinsicPairKey) retain] autorelease];

    for (NSLayoutConstraint *constraint in pair)
        [constraint setActive: NO];
    objc_setAssociatedObject(self, &intrinsicPairKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

#pragma once

#import <AppKit/NSView.h>
#import <AppKit/NSContentSizeLayoutConstraint.h>

// the intrinsic size the constraint solver reads for a view, with the priorities of its
// hugging and compression inequalities.
typedef struct {
    NSSize size;
    NSLayoutPriority hugging[2];
    NSLayoutPriority compression[2];
} NSViewIntrinsicMetrics;

// One axis of a view's intrinsic size, installed on the view by its constraint update. The solver reads it as
// the pair of hugging and compression inequalities, not as the equality it describes.
@interface _NSViewIntrinsicSizeConstraint : NSContentSizeLayoutConstraint
@end

@interface NSView (NSViewIntrinsicSize)
// The snapshot of the last constraint update for a view that does not translate its autoresizing mask, a fresh
// sample otherwise.
- (NSViewIntrinsicMetrics) _intrinsicMetricsForLayout;
- (void) _updateIntrinsicSizeConstraints;
- (void) _discardIntrinsicSizeConstraints;
@end

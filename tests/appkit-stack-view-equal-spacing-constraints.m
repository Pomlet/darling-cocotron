// Copyright (C) 2026 Lubos Dolezel
//
// A vertical equal spacing stack view that Auto Layout places keeps its views' sizes and shares
// the room between them out evenly; its fitting size is its views with the spacing between them.
// Observed on macOS (Pomlet tests/appkit/StackVerticalEqualSpacing.m). No ARC.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface MetricView : NSView {
@public
    NSSize _metric;
}
@end

@implementation MetricView
- (NSSize) intrinsicContentSize { return _metric; }
@end

static BOOL near(CGFloat a, CGFloat b) { return fabs(a - b) < 1e-6; }

static BOOL sameRect(NSRect a, NSRect b) {
    return near(NSMinX(a), NSMinX(b)) && near(NSMinY(a), NSMinY(b)) &&
           near(NSWidth(a), NSWidth(b)) && near(NSHeight(a), NSHeight(b));
}

static void test_equal_spacing(unsigned count, CGFloat spacing) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 240, 240)
                                                    styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO] autorelease];
    NSMutableArray *items = [NSMutableArray array];
    unsigned i;

    [window setReleasedWhenClosed: NO];
    for (i = 0; i < count; i++) {
        MetricView *item = [[[MetricView alloc] initWithFrame: NSZeroRect] autorelease];

        item->_metric = NSMakeSize(30 + i * 10, 20 + i * 10);
        [items addObject: item];
    }

    NSStackView *stack = [NSStackView stackViewWithViews: items];
    NSView *host = [window contentView];

    [stack setOrientation: NSUserInterfaceLayoutOrientationVertical];
    [stack setDistribution: NSStackViewDistributionEqualSpacing];
    [stack setAlignment: NSLayoutAttributeCenterX];
    [stack setSpacing: spacing];
    [stack setTranslatesAutoresizingMaskIntoConstraints: NO];
    [host addSubview: stack];

    NSSize natural = [stack fittingSize];

    CHECK(near(natural.width, count == 2 ? 40 : 50));
    CHECK(near(natural.height, (count == 2 ? 50 : 90) + (count - 1) * spacing));

    [NSLayoutConstraint activateConstraints: @[
        [[stack leadingAnchor] constraintEqualToAnchor: [host leadingAnchor] constant: 20],
        [[stack topAnchor] constraintEqualToAnchor: [host topAnchor] constant: 20],
        [[stack widthAnchor] constraintEqualToConstant: 200],
        [[stack heightAnchor] constraintEqualToConstant: 180]]];
    [window layoutIfNeeded];
    [host layoutSubtreeIfNeeded];

    NSRect two[] = { NSMakeRect(85, 160, 30, 20), NSMakeRect(80, 0, 40, 30) };
    NSRect three[] = { NSMakeRect(85, 160, 30, 20), NSMakeRect(80, 85, 40, 30), NSMakeRect(75, 0, 50, 40) };

    for (i = 0; i < count; i++) {
        NSRect frame = [[items objectAtIndex: i] frame];

        if (!sameRect(frame, count == 2 ? two[i] : three[i])) {
            fprintf(stderr, "count %u spacing %g: view %u at %s\n", count, spacing, i,
                    [NSStringFromRect(frame) UTF8String]);
            failures++;
        }
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (unsigned count = 2; count <= 3; count++)
            for (unsigned spacing = 0; spacing <= 24; spacing += 12)
                test_equal_spacing(count, spacing);
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

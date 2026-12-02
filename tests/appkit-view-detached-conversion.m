// Copyright (C) 2026 Lubos Dolezel
//
// Conversions with a nil view in a view that is in no window use the coordinates the topmost
// superview's frame is in, and a converted size has no sign. The expected values were observed on
// macOS (Pomlet tests/appkit/DetachedConversion.m). No ARC, no display server.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface FlippedView : NSView
@end

@implementation FlippedView
- (BOOL) isFlipped {
    return YES;
}
@end

static BOOL near(CGFloat actual, CGFloat expected) {
    return fabs(actual - expected) < 0.000001;
}

// Point, size and rectangle conversions from and to nil, in that order, against the expected
// values; returns the index of the first mismatch or -1.
static int mismatch(NSView *view, const CGFloat expected[16]) {
    NSPoint from = [view convertPoint: NSMakePoint(50, 50) fromView: nil];
    NSPoint to = [view convertPoint: NSMakePoint(50, 50) toView: nil];
    NSSize fromSize = [view convertSize: NSMakeSize(10, 12) fromView: nil];
    NSSize toSize = [view convertSize: NSMakeSize(10, 12) toView: nil];
    NSRect fromRect = [view convertRect: NSMakeRect(50, 50, 10, 12) fromView: nil];
    NSRect toRect = [view convertRect: NSMakeRect(50, 50, 10, 12) toView: nil];
    const CGFloat actual[16] = {
        from.x, from.y, to.x, to.y,
        fromSize.width, fromSize.height, toSize.width, toSize.height,
        fromRect.origin.x, fromRect.origin.y, fromRect.size.width, fromRect.size.height,
        toRect.origin.x, toRect.origin.y, toRect.size.width, toRect.size.height,
    };

    for (int i = 0; i < 16; i++)
        if (!near(actual[i], expected[i]))
            return i;
    return -1;
}

static BOOL unsignedSizes(NSView *view, CGFloat fromScale, CGFloat toScale) {
    const NSSize sizes[] = {{-1, -1}, {-10, 12}, {10, -12}, {0, 12}, {10, 0}};

    for (int i = 0; i < 5; i++) {
        NSSize from = [view convertSize: sizes[i] fromView: nil];
        NSSize to = [view convertSize: sizes[i] toView: nil];

        if (!near(from.width, fabs(sizes[i].width) * fromScale) ||
            !near(from.height, fabs(sizes[i].height) * fromScale) ||
            !near(to.width, fabs(sizes[i].width) * toScale) ||
            !near(to.height, fabs(sizes[i].height) * toScale))
            return NO;
    }
    return YES;
}

int main(void) {
    @autoreleasepool {
        NSView *plain = [[[NSView alloc] initWithFrame: NSMakeRect(10, 20, 100, 80)] autorelease];
        const CGFloat plainExpected[16] = {40, 30, 60, 70, 10, 12, 10, 12, 40, 30, 10, 12, 60, 70, 10, 12};
        CHECK(mismatch(plain, plainExpected) == -1);

        [plain setBounds: NSMakeRect(5, 7, 50, 40)];
        const CGFloat scaledExpected[16] = {25, 22, 100, 106, 5, 6, 20, 24, 25, 22, 5, 6, 100, 106, 20, 24};
        CHECK(mismatch(plain, scaledExpected) == -1);
        CHECK(unsignedSizes(plain, 0.5, 2));

        NSView *flipped = [[[FlippedView alloc] initWithFrame: NSMakeRect(10, 20, 100, 80)] autorelease];
        const CGFloat flippedExpected[16] = {40, 50, 60, 50, 10, 12, 10, 12, 40, 38, 10, 12, 60, 38, 10, 12};
        CHECK(mismatch(flipped, flippedExpected) == -1);
        CHECK(unsignedSizes(flipped, 1, 1));

        NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(3, 4, 20, 30)] autorelease];
        [flipped addSubview: child];
        const CGFloat childExpected[16] = {37, -16, 63, 116, 10, 12, 10, 12, 37, -16, 10, 12, 63, 116, 10, 12};
        CHECK(mismatch(child, childExpected) == -1);

        NSView *ancestor = [[[NSView alloc] initWithFrame: NSMakeRect(40, 30, 300, 200)] autorelease];
        NSView *middle = [[[NSView alloc] initWithFrame: NSMakeRect(10, 20, 100, 80)] autorelease];
        NSView *nested = [[[NSView alloc] initWithFrame: NSMakeRect(3, 4, 20, 30)] autorelease];
        [ancestor addSubview: middle];
        [middle addSubview: nested];
        const CGFloat nestedExpected[16] = {-3, -4, 103, 104, 10, 12, 10, 12, -3, -4, 10, 12, 103, 104, 10, 12};
        CHECK(mismatch(nested, nestedExpected) == -1);
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

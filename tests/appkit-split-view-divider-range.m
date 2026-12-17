// CFLAGS: -framework Foundation -framework AppKit
//
// The range a divider can move in: from the start of the subview before it to the end of the one after it, less
// the divider (https://developer.apple.com/documentation/appkit/nssplitview/minpossiblepositionofdivider(at:)).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

static NSSplitView *splitView(int panes, BOOL vertical) {
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)] autorelease];
    [split setVertical: vertical];
    for (int i = 0; i < panes; i++)
        [split addSubview: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease]];
    [split adjustSubviews];
    return split;
}

// QUIRK: a divider past the last one is measured against the split view's own edges instead of raising. See
// -[NSSplitView minPossiblePositionOfDividerAtIndex:].
static void test_quirk_missing_divider(void) {
    for (int vertical = 0; vertical < 2; vertical++) {
        NSSplitView *one = splitView(1, vertical);
        CGFloat length = vertical ? 600 : 400;
        CGFloat min = -1, max = -1;
        @try {
            min = [one minPossiblePositionOfDividerAtIndex: 0];
            max = [one maxPossiblePositionOfDividerAtIndex: 0];
        } @catch (NSException *e) {
            printf("FAIL %s split view with one subview raised %s\n", vertical ? "vertical" : "horizontal",
                   [[e reason] UTF8String]);
            failures++;
            continue;
        }
        CHECK(min == 0 && max == length - [one dividerThickness], "%s split view with one subview: %g to %g",
              vertical ? "vertical" : "horizontal", min, max);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSplitView *two = splitView(2, YES);
        CHECK([two minPossiblePositionOfDividerAtIndex: 0] == 0, "minimum %g", [two minPossiblePositionOfDividerAtIndex: 0]);
        CHECK([two maxPossiblePositionOfDividerAtIndex: 0] == 600 - [two dividerThickness], "maximum %g",
              [two maxPossiblePositionOfDividerAtIndex: 0]);
        test_quirk_missing_divider();
    }
    printf(failures ? "FAIL (%d)\n" : "SPLIT VIEW DIVIDER RANGE PASS\n", failures);
    return failures != 0;
}

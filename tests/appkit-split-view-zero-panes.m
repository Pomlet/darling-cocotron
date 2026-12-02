// Copyright (C) 2026 Lubos Dolezel
//
// -[NSSplitView adjustSubviews] with panes that all have zero length: two share the space equally;
// of three or more the first and last stay empty and the ones between share it, their ends rounded
// to whole points. Pomlet compared this against native AppKit for two to five panes. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d (vertical=%d panes=%d): %s\n", __LINE__, \
    (int) vertical, (int) panes, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (int vertical = 0; vertical < 2; vertical++) {
            for (NSUInteger panes = 2; panes <= 5; panes++) {
                NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 101, 101)] autorelease];
                [split setVertical: vertical];
                for (NSUInteger i = 0; i < panes; i++)
                    [split addSubview: [[[NSView alloc] initWithFrame: NSZeroRect] autorelease]];
                [split adjustSubviews];

                CGFloat divider = [split dividerThickness];
                CGFloat space = 101 - divider * (panes - 1);
                NSUInteger sharing = panes > 2 ? panes - 2 : panes, shared = 0;
                CGFloat expectedOrigin = 0;
                for (NSUInteger i = 0; i < panes; i++) {
                    NSRect f = [[[split subviews] objectAtIndex: i] frame];
                    CGFloat origin = vertical ? NSMinX(f) : NSMinY(f);
                    CGFloat length = vertical ? NSWidth(f) : NSHeight(f);
                    BOOL outer = panes > 2 && (i == 0 || i == panes - 1);
                    CGFloat expected = 0;
                    if (!outer) {
                        expected = floor(space * (shared + 1) / sharing + 0.5) - floor(space * shared / sharing + 0.5);
                        shared++;
                    }
                    CHECK(origin == expectedOrigin);
                    CHECK(length == expected);
                    expectedOrigin += length + divider;
                }
            }
        }
    }
    if (failures)
        return 1;
    puts("PASS");
    return 0;
}

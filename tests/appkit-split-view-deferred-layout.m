// Copyright (C) 2026 Lubos Dolezel
//
// A new NSSplitView has its layout pending, and that layout arranges the panes it was given; adding
// a pane leaves the frames alone, also through a later layout, until a layout is asked for again.
// Pomlet compared this against native AppKit (docs/appkit-deferred-split-layout.md there). No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        [split setVertical: YES];
        CHECK([split needsLayout]);

        NSView *left = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 20, 100)] autorelease];
        NSView *right = [[[NSView alloc] initWithFrame: NSMakeRect(29, 0, 60, 100)] autorelease];
        [split addSubview: left];
        [split addSubview: right];
        CHECK(NSWidth([left frame]) == 20 && NSWidth([right frame]) == 60);

        // 20 and 60 in 200 less the thick divider, as adjustSubviews arranges them
        [split layoutSubtreeIfNeeded];
        CHECK(NSWidth([left frame]) == 48 && NSWidth([right frame]) == 143);

        NSView *extra = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 100)] autorelease];
        [split addSubview: extra];
        [split layoutSubtreeIfNeeded];
        CHECK(NSWidth([left frame]) == 48 && NSWidth([right frame]) == 143);
        CHECK(NSEqualRects([extra frame], NSMakeRect(0, 0, 10, 100)));

        [split setNeedsLayout: YES];
        [split layoutSubtreeIfNeeded];
        CHECK(NSWidth([left frame]) < 48 && NSMaxX([extra frame]) == 200);
    }
    puts("PASS");
    return 0;
}

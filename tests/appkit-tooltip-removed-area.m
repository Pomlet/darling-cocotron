// Copyright (C) 2026 Lubos Dolezel
//
// Darling only (it uses the private NSToolTipWindow): the tooltip window does not retain the area it
// shows, so removing a tooltip, all tooltips or a tooltip's area from its view clears the window's
// area, cancels a pending showing and orders the window out. Another area's tooltip is left alone.
// Needs a display server for the tooltip window. No ARC.
#import <AppKit/AppKit.h>
#import <AppKit/NSToolTipWindow.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

static NSTrackingArea *toolTipArea(NSView *view, NSUInteger index) {
    NSUInteger found = 0;

    for (NSTrackingArea *area in [view trackingAreas])
        if ([area _isToolTip] && found++ == index)
            return area;
    return nil;
}

// What the window does when the pointer rests over a tooltip area.
static NSToolTipWindow *pendingTip(NSTrackingArea *area) {
    NSToolTipWindow *tip = [NSToolTipWindow sharedToolTipWindow];

    [tip setToolTip: @"tip"];
    [tip _setTrackingArea: area];
    [tip performSelector: @selector(orderFront:) withObject: nil afterDelay: 0.05];
    return tip;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];

        NSToolTipTag tag = [view addToolTipRect: NSMakeRect(0, 0, 50, 50) owner: @"one" userData: NULL];
        NSToolTipTag other = [view addToolTipRect: NSMakeRect(50, 0, 50, 50) owner: @"two" userData: NULL];
        NSToolTipWindow *tip = pendingTip(toolTipArea(view, 1));
        [view removeToolTip: tag];
        CHECK([tip _trackingArea] == toolTipArea(view, 0));

        [view removeToolTip: other];
        CHECK([tip _trackingArea] == nil);
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
        CHECK(![tip isVisible]);

        [view setToolTip: @"three"];
        pendingTip(toolTipArea(view, 0));
        [view removeAllToolTips];
        CHECK([tip _trackingArea] == nil);

        [view setToolTip: @"four"];
        NSTrackingArea *area = toolTipArea(view, 0);
        pendingTip(area);
        [tip orderFront: nil];
        [view removeTrackingArea: area];
        CHECK([tip _trackingArea] == nil && ![tip isVisible]);
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

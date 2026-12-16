/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// -[NSMenu popUpMenuPositioningItem:atLocation:inView:] with no item puts the menu's top left corner at the location
// (https://developer.apple.com/documentation/appkit/nsmenu/popup(positioning:at:in:)). A window system that keeps pop-up
// windows on screen itself (-[NSDisplay keepsPopUpWindowsOnScreen], Wayland) does not say where a window is, so the
// menu stays at the location even when the window's frame starts left of the screen; otherwise AppKit moves the menu
// onto the screen. Needs a window server. Build without ARC.
#import <AppKit/AppKit.h>
#import <AppKit/NSDisplay.h>
#import "../AppKit/NSMenu.subproj/NSMenuWindow.h"
#include <math.h>
#include <stdio.h>

static BOOL waitFor(BOOL (^condition)(void), NSTimeInterval timeout) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: timeout];
    while (!condition()) {
        if ([end timeIntervalSinceNow] <= 0)
            return NO;
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
    return YES;
}

int main(void) {
    int failures = 0;
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
        [window setContentView: content];
        [NSApp activateIgnoringOtherApps: YES];
        [window makeKeyAndOrderFront: nil];
        if (!waitFor(^BOOL { return [window isVisible]; }, 5.0)) {
            printf("menu popup screen edge: FAIL (window not shown)\n");
            return 1;
        }
        NSRect visible = [[NSScreen mainScreen] visibleFrame];
        [window setFrameOrigin: NSMakePoint(NSMinX(visible) - 150, NSMinY(visible) + 100)];
        waitFor(^BOOL { return NO; }, 0.3);
        if (NSMinX([window frame]) > NSMinX(visible) - 100) {
            printf("menu popup screen edge: FAIL (window origin %g stayed on screen)\n", NSMinX([window frame]));
            return 1;
        }

        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Context"];
        [menu setAutoenablesItems: NO];
        [menu addItemWithTitle: @"Cut" action: @selector(cut:) keyEquivalent: @""];
        [menu addItemWithTitle: @"Copy" action: @selector(copy:) keyEquivalent: @""];
        NSPoint location = NSMakePoint(100, 150);
        NSPoint expected = [window convertBaseToScreen: [content convertPoint: location toView: nil]];
        __block NSRect shown = NSZeroRect;
        NSTimer *probe = [NSTimer timerWithTimeInterval: 0.5 repeats: NO block: ^(NSTimer *timer) {
            for (NSWindow *candidate in [NSApp windows])
                if ([candidate isKindOfClass: [NSMenuWindow class]] && [candidate isVisible])
                    shown = [candidate frame];
            [menu cancelTracking];
        }];
        [[NSRunLoop currentRunLoop] addTimer: probe forMode: NSRunLoopCommonModes];
        [[NSRunLoop currentRunLoop] addTimer: probe forMode: NSEventTrackingRunLoopMode];
        [menu popUpMenuPositioningItem: nil atLocation: location inView: content];

        if (NSIsEmptyRect(shown)) {
            fprintf(stderr, "FAIL: no menu window was shown\n");
            failures++;
        } else if ([[NSDisplay currentDisplay] keepsPopUpWindowsOnScreen]) {
            if (fabs(NSMinX(shown) - expected.x) > 1 || fabs(NSMaxY(shown) - expected.y) > 1) {
                fprintf(stderr, "FAIL: menu top left (%g, %g), expected the location (%g, %g)\n",
                        NSMinX(shown), NSMaxY(shown), expected.x, expected.y);
                failures++;
            }
        } else if (NSMinX(shown) < NSMinX(visible) - 1) {
            fprintf(stderr, "FAIL: menu left edge %g is off the screen (%g)\n", NSMinX(shown), NSMinX(visible));
            failures++;
        }
        [menu release];
        [window close];
    }
    printf("menu popup screen edge: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}

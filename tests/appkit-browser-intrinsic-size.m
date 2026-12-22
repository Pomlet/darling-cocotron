// Copyright (C) 2026 Lubos Dolezel
//
// test_quirk_browser_has_no_intrinsic_size: a browser has no intrinsic content size, so a browser pinned to the
// edges of a window's content view with constraints leaves the window at its size. Its empty prototype cell
// measures 10000 x 10000; taken as the intrinsic size, it grew the window to more than 10000 points.
// Inferred from NSView's default of no intrinsic metric.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSBrowser *browser = [[[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        NSSize intrinsic = [browser intrinsicContentSize];
        expect(intrinsic.width == NSViewNoIntrinsicMetric && intrinsic.height == NSViewNoIntrinsicMetric,
              "browser has no intrinsic size");

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *content = [window contentView];
        [browser setTranslatesAutoresizingMaskIntoConstraints: NO];
        [content addSubview: browser];
        [NSLayoutConstraint activateConstraints: @[
            [[browser leadingAnchor] constraintEqualToAnchor: [content leadingAnchor]],
            [[browser trailingAnchor] constraintEqualToAnchor: [content trailingAnchor]],
            [[browser topAnchor] constraintEqualToAnchor: [content topAnchor]],
            [[browser bottomAnchor] constraintEqualToAnchor: [content bottomAnchor]],
        ]];
        [window orderFront: nil];
        [window layoutIfNeeded];

        NSSize size = [content frame].size;
        printf("content %.0f x %.0f, browser %.0f x %.0f\n", size.width, size.height,
               NSWidth([browser frame]), NSHeight([browser frame]));
        expect(NSEqualSizes(size, NSMakeSize(400, 300)), "window keeps its content size");
        expect(NSEqualSizes([browser frame].size, size), "browser fills the content view");
        [window close];
    }
    if (failures == 0)
        printf("ALL PASSED\n");
    return failures != 0;
}

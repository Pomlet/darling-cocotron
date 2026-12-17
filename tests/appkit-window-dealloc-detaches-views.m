/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// Views that outlive their window are told it goes away with viewWillMoveToWindow: nil, as the
// documentation of that method describes for window deallocation, and then report no window.
// QUIRK: they get no viewDidMoveToWindow from the deallocation, so a view that registers for the
// notifications of [self window] there is not registered for those of each window (see the QUIRK
// comment at -[NSView _detachFromDeallocatingWindow]). Removing a view from its superview still sends
// both messages.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, what) do { int ok_ = (cond); printf("%s: %s\n", ok_ ? "PASS" : "FAIL", what); if (!ok_) failures++; } while (0)

@interface MoveRecorder : NSView
@property int willToNil, didWithoutWindow;
@end

@implementation MoveRecorder
- (void) viewWillMoveToWindow: (NSWindow *) window {
    if (window == nil)
        self.willToNil++;
}

- (void) viewDidMoveToWindow {
    if (self.window == nil)
        self.didWithoutWindow++;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        MoveRecorder *content = [[MoveRecorder alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        MoveRecorder *nested = [[MoveRecorder alloc] initWithFrame: NSMakeRect(10, 10, 20, 20)];
        [content addSubview: nested];

        @autoreleasepool {
            NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                           styleMask: NSWindowStyleMaskTitled
                                                             backing: NSBackingStoreBuffered
                                                               defer: YES];
            window.releasedWhenClosed = NO;
            window.contentView = content;
            CHECK(content.window == window && nested.window == window, "the views are in the window");
#if !__has_feature(objc_arc)
            [window release];
#endif
        }
        @autoreleasepool {
            [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate date] inMode: NSDefaultRunLoopMode dequeue: YES];
        }

        CHECK(content.window == nil && nested.window == nil, "views that outlive their window report no window");
        CHECK(content.willToNil == 1 && nested.willToNil == 1, "the window's deallocation sends viewWillMoveToWindow: nil");
        CHECK(content.didWithoutWindow == 0 && nested.didWithoutWindow == 0,
              "QUIRK: the window's deallocation sends no viewDidMoveToWindow");

        NSWindow *other = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                      styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered
                                                          defer: YES];
        other.releasedWhenClosed = NO;
        [other.contentView addSubview: nested];
        [nested removeFromSuperview];
        CHECK(nested.willToNil == 2 && nested.didWithoutWindow == 1,
              "removing a view from its superview sends viewWillMoveToWindow: nil and viewDidMoveToWindow");
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}

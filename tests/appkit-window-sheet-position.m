// Copyright (C) 2026 Lubos Dolezel
//
// A sheet attaches just below the title bar of its window, centred on it, and the window's delegate can move
// it with window:willPositionSheet:usingRect:, whose rect (window coordinates) starts as the top of the content
// area across the window's width
// (https://developer.apple.com/documentation/appkit/nswindowdelegate/window(_:willpositionsheet:using:)).
// Where the window system places windows itself (Wayland) only what AppKit asks the delegate is checked.
// Needs a window system connection. Build without ARC.
#import <AppKit/AppKit.h>
#import <AppKit/NSDisplay.h>
#include <math.h>
#include <stdio.h>

@interface Delegate : NSObject <NSWindowDelegate> {
@public
    int asked;
    NSRect proposed;
    BOOL move;
}
@end

@implementation Delegate
- (NSRect) window: (NSWindow *) window willPositionSheet: (NSWindow *) sheet usingRect: (NSRect) rect {
    asked++;
    proposed = rect;
    if (move)
        rect.origin.y -= 30;
    return rect;
}
@end

static int failures;

static void check(BOOL ok, const char *what) {
    if (!ok) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSRect present(NSWindow *window) {
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
    [window beginSheet: sheet completionHandler: nil];
    spin(0.3);
    NSRect frame = [sheet frame];
    [window endSheet: sheet];
    spin(0.2);
    [sheet release];
    return frame;
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        BOOL placed = ![[NSDisplay currentDisplay] keepsPopUpWindowsOnScreen];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 400, 300)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setReleasedWhenClosed: NO];
        Delegate *delegate = [[Delegate alloc] init];
        [window setDelegate: delegate];
        [window makeKeyAndOrderFront: nil];
        spin(0.3);

        NSRect frame = [window frame];
        NSRect content = [window contentRectForFrameRect: frame];
        NSRect sheet = present(window);
        check(delegate->asked > 0, "the delegate is asked where the sheet goes");
        check(fabs(NSMinY(delegate->proposed) - (NSMaxY(content) - NSMinY(frame))) < 1 &&
                      NSMinX(delegate->proposed) == 0 && NSWidth(delegate->proposed) == NSWidth(frame),
              "the proposed rect is the top of the content area across the window");
        if (placed) {
            check(fabs(NSMaxY(sheet) - NSMaxY(content)) < 1, "the sheet hangs from the top of the content area");
            check(fabs(NSMidX(sheet) - NSMidX(frame)) < 1, "the sheet is centred on the window");
        }

        delegate->move = YES;
        sheet = present(window);
        if (placed)
            check(fabs(NSMaxY(sheet) - (NSMaxY(content) - 30)) < 1, "the delegate's rect moves the sheet");

        [window setDelegate: nil];
        [delegate release];
        [window close];
        [window release];
    }
    printf("window sheet position: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}

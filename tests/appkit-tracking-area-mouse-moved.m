// Copyright (C) 2026 Lubos Dolezel
//
// The owner of a tracking area with NSTrackingMouseMoved gets mouseMoved: while the pointer is in the area, also in
// a window that does not accept mouse-moved events
// (https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/TrackingAreaObjects/TrackingAreaObjects.html;
// acceptsMouseMovedEvents is for the window's own NSMouseMoved events). The owner of an area the pointer is not in
// gets none. The pointer is moved with CGWarpMouseCursorPosition. Needs an X server with a window manager. Build
// without ARC.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static BOOL waitFor(BOOL (^condition)(void), NSTimeInterval timeout) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: timeout];
    while (!condition()) {
        if ([end timeIntervalSinceNow] <= 0)
            return NO;
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
    return YES;
}

@interface Recorder : NSObject {
@public
    int entered, exited, moved;
    NSPoint lastMoved;
}
@end
@implementation Recorder
- (void) mouseEntered: (NSEvent *) event {
    entered++;
}
- (void) mouseExited: (NSEvent *) event {
    exited++;
}
- (void) mouseMoved: (NSEvent *) event {
    moved++;
    lastMoved = [event locationInWindow];
}
@end

static NSWindow *window;
static CGFloat screenHeight;

static void movePointer(CGFloat x, CGFloat y) {
    NSPoint screen = [window convertBaseToScreen: [[window contentView] convertPoint: NSMakePoint(x, y) toView: nil]];
    CGWarpMouseCursorPosition(CGPointMake(screen.x, screenHeight - screen.y));
}

static NSTrackingArea *addArea(NSView *view, NSRect rect, Recorder *owner) {
    NSTrackingArea *area = [[NSTrackingArea alloc]
            initWithRect: rect
                 options: NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways
                   owner: owner
                userInfo: nil];
    [view addTrackingArea: area];
    return area;
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        screenHeight = [[NSScreen mainScreen] frame].size.height;
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                             styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
        [window setContentView: view];
        Recorder *left = [[Recorder alloc] init];
        Recorder *right = [[Recorder alloc] init];
        addArea(view, NSMakeRect(0, 0, 150, 100), left);
        addArea(view, NSMakeRect(250, 0, 150, 100), right);

        [NSApp activateIgnoringOtherApps: YES];
        [window makeKeyAndOrderFront: nil];
        if (!waitFor(^BOOL { return [window isVisible]; }, 5.0)) {
            printf("FAILED\n");
            return 1;
        }
        expect(![window acceptsMouseMovedEvents], "the window does not accept mouse-moved events");

        movePointer(200, 250); // in neither area
        waitFor(^BOOL { return NO; }, 0.5);
        movePointer(50, 50);
        expect(waitFor(^BOOL { return left->entered == 1; }, 3.0), "mouseEntered: is sent");

        int before = left->moved;
        movePointer(100, 60);
        expect(waitFor(^BOOL { return left->moved > before && left->lastMoved.x > 95; }, 3.0),
               "mouseMoved: is sent while the pointer moves in the area");
        expect(right->moved == 0, "the owner of an area the pointer is not in gets no mouseMoved:");

        movePointer(200, 250);
        expect(waitFor(^BOOL { return left->exited == 1; }, 3.0), "mouseExited: is sent");
        before = left->moved;
        movePointer(210, 240);
        waitFor(^BOOL { return NO; }, 0.5);
        expect(left->moved == before, "no mouseMoved: after the pointer left the area");
        expect(right->moved == 0 && right->entered == 0, "the other area saw nothing");
    }
    printf(failures ? "FAILED\n" : "OK\n");
    return failures != 0;
}

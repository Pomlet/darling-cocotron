/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A control without a cell (an NSControl subclass whose +cellClass is nil) is enabled when created and keeps the
// state -setEnabled: gives it. A mouse down it does not handle itself goes up the responder chain, like any view's,
// so an enclosing view can act on it; a disabled one keeps the click.
// Prints PASS or FAIL.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static int containerDowns;

@interface CelllessControl : NSControl
@end
@implementation CelllessControl
+ (Class) cellClass { return nil; }
@end

@interface Container : NSView
@end
@implementation Container
- (void) mouseDown: (NSEvent *) event { containerDowns++; }
@end

static NSEvent *mouse(NSEventType type, NSWindow *window) {
    return [NSEvent mouseEventWithType: type location: NSMakePoint(20, 20) modifierFlags: 0 timestamp: 0
                          windowNumber: [window windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CelllessControl *control = [[CelllessControl alloc] initWithFrame: NSMakeRect(10, 10, 80, 20)];

        CHECK([control cell] == nil, "the control has a cell");
        CHECK([control isEnabled], "a new control without a cell is disabled");
        [control setEnabled: NO];
        CHECK(![control isEnabled], "setEnabled: NO did not disable it");
        [control setEnabled: YES];
        CHECK([control isEnabled], "setEnabled: YES did not enable it again");

        NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)];
        [button setEnabled: NO];
        CHECK(![button isEnabled] && ![[button cell] isEnabled], "a control with a cell no longer keeps the state in its cell");

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100)
                                                       styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
        Container *container = [[Container alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
        [window setContentView: container];
        [container addSubview: control];

        // A pending release ends the tracking loop of an implementation that keeps the click.
        [NSApp postEvent: mouse(NSLeftMouseUp, window) atStart: NO];
        [control mouseDown: mouse(NSLeftMouseDown, window)];
        CHECK(containerDowns == 1, "the enclosing view got %d mouse downs from the control, not 1", containerDowns);

        [control setEnabled: NO];
        [control mouseDown: mouse(NSLeftMouseDown, window)];
        CHECK(containerDowns == 1, "a disabled control passed its click on");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}

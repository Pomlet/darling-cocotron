/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A menu item with a view (Apple, "Views in Menu Items", Application Menu and Pop-up List Programming Topics): the
// view is shown in the item's row, the item is never narrower than the view and a width-sizable view fills the
// menu's width, the view receives the mouse events, and a click in it neither sends the item's action nor closes the
// menu. -enclosingMenuItem of the view and its subviews is the item while the menu is open.
// Prints PASS or FAIL. Needs a window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static int actions, downs, ups;

@interface Target : NSObject
@end
@implementation Target
- (void) action: (id) sender { actions++; }
@end

@interface ItemView : NSView
@end
@implementation ItemView
- (void) drawRect: (NSRect) rect { [[NSColor redColor] set]; NSRectFill([self bounds]); }
- (void) mouseDown: (NSEvent *) event { downs++; }
- (void) mouseUp: (NSEvent *) event { ups++; }
@end

static void later(NSTimeInterval seconds, void (^block)(void)) {
    NSTimer *timer = [NSTimer timerWithTimeInterval: seconds repeats: NO block: ^(NSTimer *t) { block(); }];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
}

static void post(NSEventType type, NSWindow *window, NSPoint location) {
    [NSApp postEvent: [NSEvent mouseEventWithType: type location: location modifierFlags: 0 timestamp: [NSDate timeIntervalSinceReferenceDate]
                                     windowNumber: [window windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]
             atStart: NO];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        Target *target = [[Target alloc] init];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 400, 300)
                                                       styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];

        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Gallery"];
        NSMenuItem *viewItem = [menu addItemWithTitle: @"Gallery" action: @selector(action:) keyEquivalent: @""];
        [viewItem setTarget: target];
        ItemView *view = [[ItemView alloc] initWithFrame: NSMakeRect(0, 0, 320, 120)];
        NSView *inner = [[NSView alloc] initWithFrame: NSMakeRect(10, 10, 20, 20)];
        [view addSubview: inner];
        [viewItem setView: view];
        [[menu addItemWithTitle: @"Plain item" action: @selector(action:) keyEquivalent: @""] setTarget: target];

        NSMenuItem *wideItem = [[NSMenuItem alloc] initWithTitle: @"" action: NULL keyEquivalent: @""];
        NSView *wide = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 30)];
        [wide setAutoresizingMask: NSViewWidthSizable];
        [wideItem setView: wide];
        [menu addItem: wideItem];

        __block NSWindow *menuWindow = nil;
        __block NSRect viewFrame = NSZeroRect;
        later(0.5, ^{
            menuWindow = [view window];
            viewFrame = [view convertRect: [view bounds] toView: nil];
            CHECK(menuWindow != nil && [menuWindow isVisible], "the item's view is not in a visible window");
            CHECK(NSWidth([menuWindow frame]) >= 320, "the menu (%g wide) is narrower than the view", NSWidth([menuWindow frame]));
            CHECK(NSEqualSizes([view frame].size, NSMakeSize(320, 120)), "the view was resized to %s", [NSStringFromSize([view frame].size) UTF8String]);
            CHECK(NSWidth([wide frame]) >= 320, "the width-sizable view is %g wide, not the menu's width", NSWidth([wide frame]));
            CHECK([wide window] == menuWindow && NSMinY([wide convertRect: [wide bounds] toView: nil]) < NSMinY(viewFrame),
                  "the second view is not below the first");
            CHECK([inner enclosingMenuItem] == viewItem, "enclosingMenuItem of a subview is not the item");

            NSPoint centre = NSMakePoint(NSMidX(viewFrame), NSMidY(viewFrame));
            post(NSLeftMouseDown, menuWindow, centre);
            post(NSLeftMouseUp, menuWindow, centre);
        });
        __block BOOL openAfterClick = NO;
        later(1.5, ^{
            openAfterClick = [menuWindow isVisible];
            [menu cancelTracking];
        });
        [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(40, 250) inView: [window contentView]];

        CHECK(downs == 1 && ups == 1, "the view got %d presses and %d releases, not one each", downs, ups);
        CHECK(actions == 0, "a click in the view sent the item's action");
        CHECK(openAfterClick, "a click in the view closed the menu");
        CHECK([view superview] == nil || [view window] == nil || ![[view window] isVisible], "the view stayed on screen after the menu closed");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}

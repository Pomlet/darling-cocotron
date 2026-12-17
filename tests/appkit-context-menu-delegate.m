// A contextual menu shown with +[NSMenu popUpContextMenu:withEvent:forView:] is tracked like any pop-up menu: its
// delegate gets -menuNeedsUpdate: and -menuWillOpen: before it is shown, so a delegate may fill an empty menu then
// (NSMenuDelegate documentation), and -menuDidClose: after. The view is told before and after with
// -willOpenMenu:withEvent: and -didCloseMenu:withEvent:, and -cancelTracking ends the menu.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static NSMutableArray *events;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface FillingDelegate : NSObject <NSMenuDelegate>
@end

@implementation FillingDelegate
- (void) menuNeedsUpdate: (NSMenu *) menu {
    [events addObject: @"needs update"];
    if ([menu numberOfItems] == 0)
        [menu addItemWithTitle: @"Copy" action: @selector(copy:) keyEquivalent: @""];
}

- (void) menuWillOpen: (NSMenu *) menu {
    [events addObject: [NSString stringWithFormat: @"will open %ld", (long) [menu numberOfItems]]];
}

- (void) menuDidClose: (NSMenu *) menu {
    [events addObject: @"did close"];
}
@end

@interface ContextView : NSView
@end

@implementation ContextView
- (void) willOpenMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    [events addObject: @"view will open"];
}

- (void) didCloseMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    [events addObject: @"view did close"];
}
@end

static void later(NSTimeInterval seconds, void (^block)(void)) {
    NSTimer *timer = [NSTimer timerWithTimeInterval: seconds repeats: NO block: ^(NSTimer *t) { block(); }];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
}

static NSInteger visibleWindowsBesides(NSWindow *window) {
    NSInteger count = 0;
    for (NSWindow *other in [NSApp windows])
        if (other != window && [other isVisible])
            count++;
    return count;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        events = [NSMutableArray array];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 200, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        ContextView *view = [[[ContextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
        [window setContentView: view];
        [window orderFront: nil];

        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Context"] autorelease];
        FillingDelegate *delegate = [[[FillingDelegate alloc] init] autorelease];
        [menu setDelegate: delegate];
        NSEvent *click = [NSEvent mouseEventWithType: NSEventTypeRightMouseDown
                                            location: NSMakePoint(50, 150)
                                       modifierFlags: 0
                                           timestamp: [[NSProcessInfo processInfo] systemUptime]
                                        windowNumber: [window windowNumber]
                                             context: nil
                                         eventNumber: 0
                                          clickCount: 1
                                            pressure: 1];

        __block NSInteger shown = -1;
        later(0.5, ^{
            shown = visibleWindowsBesides(window);
            [events addObject: @"cancelling"];
            [menu cancelTracking];
        });
        [NSMenu popUpContextMenu: menu withEvent: click forView: view];
        [events addObject: @"returned"];

        NSArray *expected = @[ @"view will open", @"needs update", @"will open 1", @"cancelling", @"did close",
                               @"view did close", @"returned" ];
        CHECK([events isEqual: expected], "events %s", [[events componentsJoinedByString: @", "] UTF8String]);
        CHECK(shown == 1, "%ld windows besides the clicked one were visible while the menu was tracked", (long) shown);
        CHECK(visibleWindowsBesides(window) == 0, "the menu window stayed visible after the menu closed");
    }
    printf(failures ? "FAIL (%d)\n" : "CONTEXT MENU DELEGATE PASS\n", failures);
    return failures != 0;
}

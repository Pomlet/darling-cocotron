// SPDX-License-Identifier: MIT
// Pomlet. Run with a window server and the in-window menu strip, like
// appkit-menu-bar-arrow-keys.m. All input is posted to this test's window.
// A menu of the bar that is empty until its delegate fills it in -menuWillOpen:, as Microsoft Word's
// menus are, opens with those items: -menuNeedsUpdate: and then -menuWillOpen: come before the menu's
// window is made. A menu that stays empty opens no window, and its -menuWillOpen: is balanced by
// -menuDidClose:.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

@interface NSView (MenuTrackingTest)
- (NSMenuItem *) trackForEvent: (NSEvent *) event;
@end

static NSView *menuView(NSView *view, NSMenu *menu) {
    if ([view menu] == menu)
        return view;
    for (NSView *child in [view subviews]) {
        NSView *found = menuView(child, menu);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSEvent *mouseEvent(NSEventType type, NSWindow *window, NSPoint point) {
    return [NSEvent mouseEventWithType: type location: point modifierFlags: 0
                             timestamp: [NSDate timeIntervalSinceReferenceDate]
                          windowNumber: [window windowNumber] context: nil
                           eventNumber: 0 clickCount: 1 pressure: 0];
}

static NSEvent *escape(NSWindow *window) {
    unichar character = 033;
    NSString *string = [NSString stringWithCharacters: &character length: 1];
    return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0
                           timestamp: [NSDate timeIntervalSinceReferenceDate]
                        windowNumber: [window windowNumber] context: nil characters: string
         charactersIgnoringModifiers: string isARepeat: NO keyCode: 53];
}

@interface Lazy : NSObject <NSMenuDelegate> {
@public
    NSWindow *window;
    NSView *barView;
    BOOL fills;
    NSMutableString *calls;
    int openMenus;
    NSUInteger step;
    BOOL filledMenuShown;
}
@end

@implementation Lazy
- (void) menuNeedsUpdate: (NSMenu *) menu {
    [calls appendString: @"update "];
}
- (void) menuWillOpen: (NSMenu *) menu {
    [calls appendString: @"open "];
    openMenus++;
    if (fills && [menu numberOfItems] == 0) {
        [menu addItemWithTitle: @"Filled" action: @selector(description) keyEquivalent: @""];
        [menu addItemWithTitle: @"Late" action: @selector(description) keyEquivalent: @""];
    }
}
- (void) menuDidClose: (NSMenu *) menu {
    [calls appendString: @"close "];
    openMenus--;
}
- (void) timeout: (NSTimer *) timer {
    printf("FAIL: menu tracking did not finish (calls: %s)\n", [calls UTF8String]);
    exit(1);
}
- (void) tick: (NSTimer *) timer {
    if (step++ == 0) {
        for (NSWindow *shown in [NSApp windows])
            if (shown != window && [shown isVisible] && [[shown className] isEqualToString: @"NSMenuWindow"])
                filledMenuShown = NSHeight([shown frame]) > 2 * [NSFont menuFontOfSize: 0].pointSize;
        return;
    }
    [NSApp postEvent: escape(window) atStart: NO];
    [timer invalidate];
}
@end

static NSMenuItem *openFirstTitle(Lazy *lazy) {
    NSTimer *events = [NSTimer timerWithTimeInterval: 0.3 target: lazy selector: @selector(tick:)
                                            userInfo: nil repeats: YES];
    NSTimer *deadline = [NSTimer timerWithTimeInterval: 5 target: lazy selector: @selector(timeout:)
                                              userInfo: nil repeats: NO];
    [[NSRunLoop currentRunLoop] addTimer: events forMode: NSEventTrackingRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer: deadline forMode: NSEventTrackingRunLoopMode];
    NSPoint point = [lazy->barView convertPoint: NSMakePoint(15, NSMidY([lazy->barView bounds])) toView: nil];
    NSMenuItem *chosen = [lazy->barView trackForEvent: mouseEvent(NSLeftMouseDown, lazy->window, point)];
    [events invalidate];
    [deadline invalidate];
    return chosen;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        Lazy *lazy = [[Lazy alloc] init];
        lazy->calls = [NSMutableString new];
        NSMenu *bar = [[NSMenu alloc] initWithTitle: @"Menu test"];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Lazy"];
        [menu setDelegate: lazy];
        [[bar addItemWithTitle: @"Lazy" action: NULL keyEquivalent: @""] setSubmenu: menu];
        [NSApp setMainMenu: bar];
        lazy->window = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 360, 200)
                styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
        [lazy->window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        lazy->barView = menuView([[lazy->window contentView] superview], bar);
        if (lazy->barView == nil) {
            printf("FAIL: window menu bar is missing\n");
            return 1;
        }

        int failures = 0;
        openFirstTitle(lazy);
        BOOL stayedEmpty = [lazy->calls isEqualToString: @"update open close "] && lazy->openMenus == 0 &&
                           !lazy->filledMenuShown;
        printf("%s: a menu that stays empty is updated, opened and closed, and shows no window (calls: %s)\n",
               stayedEmpty ? "PASS" : "FAIL", [lazy->calls UTF8String]);
        failures += !stayedEmpty;

        [lazy->calls setString: @""];
        lazy->fills = YES;
        lazy->step = 0;
        openFirstTitle(lazy);
        BOOL filled = [lazy->calls isEqualToString: @"update open close "] && lazy->filledMenuShown &&
                      [menu numberOfItems] == 2 && lazy->openMenus == 0;
        printf("%s: items added in -menuWillOpen: are shown in the menu that opens (calls: %s)\n",
               filled ? "PASS" : "FAIL", [lazy->calls UTF8String]);
        failures += !filled;
        return failures ? 1 : 0;
    }
}

/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A submenu opens beside its parent menu, on the right, and on the left when there is no room on the right; it never
// covers the item that opened it. The menu is popped up near the right edge of a window as wide as the screen's
// visible frame (Wayland: a tiling compositor sizes it so; elsewhere it is sized so), the first item's submenu is
// opened with the arrow keys and the submenu must not overlap the parent menu horizontally.
// Prints PASS or FAIL. Needs a window server. Build without ARC.
#import <AppKit/AppKit.h>
#import "../AppKit/NSMenu.subproj/NSMenuWindow.h"
#include <stdio.h>

static NSWindow *hostWindow;
static NSMenu *menu;
static NSRect parentFrame, submenuFrame;
static int menuWindows;

static void postKey(unichar character, unsigned short keyCode) {
    NSString *characters = [NSString stringWithCharacters: &character length: 1];
    NSEvent *event = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                  windowNumber: [hostWindow windowNumber] context: nil characters: characters
                   charactersIgnoringModifiers: characters isARepeat: NO keyCode: keyCode];
    [NSApp postEvent: event atStart: NO];
}

static void examine(void) {
    for (NSWindow *window in [NSApp windows]) {
        if (![window isKindOfClass: [NSMenuWindow class]] || ![window isVisible])
            continue;
        menuWindows++;
        if ([[(NSMenuWindow *) window menuView] menu] == menu)
            parentFrame = [window frame];
        else
            submenuFrame = [window frame];
    }
    [menu cancelTracking];
}

int main(void) {
    int failures = 0;
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSRect visible = [[NSScreen mainScreen] visibleFrame];
        hostWindow = [[NSWindow alloc] initWithContentRect: NSInsetRect(visible, 0, 40)
                                                 styleMask: NSWindowStyleMaskTitled
                                                   backing: NSBackingStoreBuffered
                                                     defer: NO];
        [hostWindow makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 1.0];
        while ([end timeIntervalSinceNow] > 0)
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];

        menu = [[NSMenu alloc] initWithTitle: @"menu"];
        [menu setAutoenablesItems: NO];
        NSMenuItem *item = [menu addItemWithTitle: @"Recent Documents" action: NULL keyEquivalent: @""];
        NSMenu *submenu = [[NSMenu alloc] initWithTitle: @"Recent Documents"];
        [submenu setAutoenablesItems: NO];
        [submenu addItemWithTitle: @"A document with a long name.pptx" action: NULL keyEquivalent: @""];
        [item setSubmenu: submenu];
        [menu addItemWithTitle: @"Plain item" action: NULL keyEquivalent: @""];

        NSView *content = [hostWindow contentView];
        NSPoint location = NSMakePoint(NSWidth([content bounds]) - [menu size].width - 20, NSHeight([content bounds]) - 40);
        NSTimer *open = [NSTimer timerWithTimeInterval: 0.5 repeats: NO block: ^(NSTimer *timer) {
            postKey(NSDownArrowFunctionKey, 125);
            postKey(NSRightArrowFunctionKey, 124);
        }];
        NSTimer *probe = [NSTimer timerWithTimeInterval: 1.5 repeats: NO block: ^(NSTimer *timer) { examine(); }];
        for (NSTimer *timer in @[ open, probe ]) {
            [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
            [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSEventTrackingRunLoopMode];
        }
        [menu popUpMenuPositioningItem: nil atLocation: location inView: content];

        if (menuWindows != 2 || NSIsEmptyRect(parentFrame) || NSIsEmptyRect(submenuFrame)) {
            printf("FAIL: %d menu windows open, expected the menu and its submenu\n", menuWindows);
            failures++;
        } else if (NSMaxX(submenuFrame) > NSMinX(parentFrame) + 1 && NSMinX(submenuFrame) < NSMaxX(parentFrame) - 1) {
            printf("FAIL: submenu %s overlaps its parent menu %s\n", [NSStringFromRect(submenuFrame) UTF8String],
                   [NSStringFromRect(parentFrame) UTF8String]);
            failures++;
        }
        [hostWindow close];
    }
    printf("menu submenu flip: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}

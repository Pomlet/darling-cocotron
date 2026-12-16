// Copyright (C) 2026 Lubos Dolezel
//
// NSPopover closes by itself according to its behavior
// (https://developer.apple.com/documentation/appkit/nspopover/behavior-swift.enum): a transient popover when the user
// clicks outside it, unless the delegate's popoverShouldClose: says no; a semitransient one when the user clicks in
// the window of its positioning view, not in another window; an application-defined one only when that window closes.
// Clicks are dispatched with -[NSApplication sendEvent:]. A plain Escape in the positioning view's window closes
// transient and semitransient popovers, not application-defined ones (quirk, see NSPopover.m). Needs a window system connection. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface Delegate : NSObject <NSPopoverDelegate> {
@public
    BOOL allow;
    int asked;
}
@end

@implementation Delegate
- (BOOL) popoverShouldClose: (NSPopover *) popover {
    asked++;
    return allow;
}
@end

static int failures;

static void check(BOOL ok, const char *what) {
    if (!ok) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

static NSWindow *newWindow(NSRect frame) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    [window orderFront: nil];
    return window;
}

static void click(NSWindow *window) {
    NSEvent *event = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: NSMakePoint(10, 10)
                                   modifierFlags: 0 timestamp: 0 windowNumber: [window windowNumber] context: nil
                                     eventNumber: 0 clickCount: 1 pressure: 1];
    [NSApp sendEvent: event];
}

static void escape(NSWindow *window, NSEventModifierFlags flags) {
    NSEvent *event = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: flags
                                     timestamp: 0 windowNumber: [window windowNumber] context: nil
                                    characters: @"\033" charactersIgnoringModifiers: @"\033" isARepeat: NO
                                       keyCode: 53];
    [NSApp sendEvent: event];
}

static NSPopover *show(NSPopoverBehavior behavior, NSWindow *window, Delegate *delegate) {
    NSPopover *popover = [[NSPopover alloc] init];
    NSViewController *controller = [[NSViewController alloc] init];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 120, 60)] autorelease]];
    [popover setContentViewController: controller];
    [controller release];
    [popover setBehavior: behavior];
    [popover setAnimates: NO];
    [popover setDelegate: delegate];
    [popover showRelativeToRect: NSMakeRect(20, 20, 40, 20) ofView: [window contentView] preferredEdge: NSMinYEdge];
    return popover;
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        NSWindow *host = newWindow(NSMakeRect(100, 100, 300, 200));
        NSWindow *other = newWindow(NSMakeRect(450, 100, 200, 200));
        Delegate *delegate = [[Delegate alloc] init];

        delegate->allow = NO;
        NSPopover *popover = show(NSPopoverBehaviorTransient, host, delegate);
        check([popover isShown], "transient popover shown");
        click([[[popover contentViewController] view] window]);
        check([popover isShown] && delegate->asked == 0, "transient popover stays open on a click inside it");
        click(other);
        check([popover isShown] && delegate->asked == 1, "transient popover asks its delegate on a click outside");
        delegate->allow = YES;
        click(host);
        check(![popover isShown], "transient popover closes on a click outside");
        click(host);
        check(delegate->asked == 2, "a closed popover no longer watches clicks");
        [popover setDelegate: nil];
        [popover release];

        popover = show(NSPopoverBehaviorSemitransient, host, nil);
        click(other);
        check([popover isShown], "semitransient popover stays open on a click in another window");
        click(host);
        check(![popover isShown], "semitransient popover closes on a click in its positioning view's window");
        [popover release];

        delegate->allow = NO;
        popover = show(NSPopoverBehaviorTransient, host, delegate);
        escape(host, NSEventModifierFlagShift);
        check([popover isShown] && delegate->asked == 2, "shift-Escape leaves a transient popover open");
        escape(host, 0);
        check([popover isShown] && delegate->asked == 3, "Escape asks a transient popover's delegate (quirk)");
        delegate->allow = YES;
        escape(host, 0);
        check(![popover isShown], "Escape closes a transient popover (quirk)");
        [popover setDelegate: nil];
        [popover release];

        popover = show(NSPopoverBehaviorSemitransient, host, nil);
        escape(other, 0);
        check([popover isShown], "Escape in another window leaves a semitransient popover open");
        escape(host, 0);
        check(![popover isShown], "Escape closes a semitransient popover (quirk)");
        [popover release];

        popover = show(NSPopoverBehaviorApplicationDefined, host, nil);
        escape(host, 0);
        check([popover isShown], "Escape leaves an application-defined popover open");
        click(host);
        click(other);
        check([popover isShown], "application-defined popover stays open on clicks");
        [host close];
        check(![popover isShown], "popover closes with its positioning view's window");
        [popover release];

        [delegate release];
        [other close];
    }
    printf("popover behavior: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}

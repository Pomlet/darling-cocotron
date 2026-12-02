// Copyright (C) 2026 Lubos Dolezel
// Pomlet guest test: a window made key while the application launches becomes key once the
// application has activated at the end of launching, after applicationDidFinishLaunching:, and a modal
// session begun while launching activates the application first.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static NSMutableArray *g_events;

@interface Delegate : NSObject <NSApplicationDelegate>
@property (retain) NSWindow *document;
@property BOOL modal;
@end

@implementation Delegate
- (NSWindow *) newWindow {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(becameKey:)
                                                 name: NSWindowDidBecomeKeyNotification object: window];
    return window;
}

- (void) becameKey: (NSNotification *) note {
    [g_events addObject: [note object] == [self document] ? @"documentKey" : @"modalKey"];
}

- (void) applicationWillFinishLaunching: (NSNotification *) note {
    [self setDocument: [[self newWindow] autorelease]];
    [[self document] makeKeyAndOrderFront: nil];
    CHECK(![NSApp isActive] && [NSApp keyWindow] == nil);
}

- (void) applicationDidBecomeActive: (NSNotification *) note {
    [g_events addObject: @"active"];
}

- (void) applicationDidFinishLaunching: (NSNotification *) note {
    [g_events addObject: @"didFinish"];
    CHECK(![NSApp isActive] && ![[self document] isKeyWindow]);
    if ([self modal]) {
        NSWindow *panel = [self newWindow];
        NSModalSession session = [NSApp beginModalSessionForWindow: panel];
        CHECK([NSApp isActive]);
        [NSApp endModalSession: session];
        [panel orderOut: nil];
        [panel release];
    }
    [NSApp stop: nil];
    [NSApp postEvent: [NSEvent otherEventWithType: NSEventTypeApplicationDefined location: NSZeroPoint
                                    modifierFlags: 0 timestamp: 0 windowNumber: 0 context: nil
                                          subtype: 0 data1: 0 data2: 0]
             atStart: NO];
}
@end

// LAUNCH_MODAL=1 begins a modal session in applicationDidFinishLaunching:.
int main(void)
{
    @autoreleasepool {
        g_events = [NSMutableArray array];
        [NSApplication sharedApplication];
        Delegate *delegate = [[Delegate new] autorelease];
        [delegate setModal: getenv("LAUNCH_MODAL") != NULL];
        [NSApp setDelegate: delegate];
        [NSApp run];

        // With the modal session too the document window becomes key first: the session activates the application.
        NSArray *expected = @[ @"didFinish", @"active", @"documentKey" ];
        CHECK([[g_events subarrayWithRange: NSMakeRange(0, MIN([g_events count], 3))] isEqual: expected]);
        CHECK([NSApp isActive]);
        if (![delegate modal])
            CHECK([[delegate document] isKeyWindow]);
        printf("events %s\n", [[g_events componentsJoinedByString: @" "] UTF8String]);
    }
    if (g_failures == 0)
        printf("PASS\n");
    return g_failures != 0;
}

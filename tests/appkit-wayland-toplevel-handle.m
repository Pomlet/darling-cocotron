// Copyright (C) 2026 Lubos Dolezel
// Pomlet contract: on the Wayland backend a subwindow with a toplevel handler learns its
// window's xdg-foreign handle while the window is mapped, and that the window is unmapped when it is
// ordered out; another client (the native web view) places its own window over it with the handle.
// Needs a compositor with xdg-foreign v2 (sway, KWin, Mutter).
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CGSubWindow.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface NSWindow (SubWindows)
- (CGSubWindow *)_createSubWindowWithFrame:(CGRect)frame;
@end

@interface CGSubWindow (NativeToplevel)
- (void)setToplevelHandler:(void (^)(NSString *handle, BOOL mapped))handler;
@end

static NSString *lastHandle;
static BOOL lastMapped;
static long calls;

static void spinUntil(BOOL (^done)(void))
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!done() && [end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]
                                               inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event != nil)
            [NSApp sendEvent:event];
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered defer:NO];
        CGSubWindow *sub = [[window _createSubWindowWithFrame:CGRectMake(10, 10, 100, 80)] retain];
        CHECK([sub respondsToSelector:@selector(setToplevelHandler:)]);
        if (![sub respondsToSelector:@selector(setToplevelHandler:)]) {
            printf("FAILED\n");
            return 1;
        }

        [sub setToplevelHandler:^(NSString *handle, BOOL mapped) {
            [lastHandle release];
            lastHandle = [handle copy];
            lastMapped = mapped;
            calls++;
        }];
        CHECK(calls == 1);
        CHECK(lastHandle == nil && !lastMapped);

        [window orderFront:nil];
        spinUntil(^{ return (BOOL)(lastHandle != nil); });
        CHECK(lastMapped);
        CHECK([lastHandle length] > 0);
        NSString *first = [[lastHandle copy] autorelease];

        [window orderOut:nil];
        spinUntil(^{ return (BOOL)!lastMapped; });
        CHECK(!lastMapped);
        CHECK(lastHandle == nil);

        // A handle lasts only while its surface is a toplevel, so mapping again exports a new one.
        [window orderFront:nil];
        spinUntil(^{ return (BOOL)(lastHandle != nil); });
        CHECK(lastMapped);
        CHECK([lastHandle length] > 0 && ![lastHandle isEqualToString:first]);

        [sub setToplevelHandler:nil];
        long before = calls;
        [window orderOut:nil];
        spinUntil(^{ return NO; });
        CHECK(calls == before);

        [sub release];
        [window close];
    }
    printf("%s\n", failures ? "FAILED" : "PASS");
    return failures != 0;
}

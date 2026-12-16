// Copyright (C) 2026 Lubos Dolezel
//
// A window's layer tree composited with OpenGL is presented by one swap per
// composite, the one CALayerContext's -flush makes before it presents the
// subwindow. The renderer ends its pass with glFlush(), which swaps a
// single-buffered context (QA1158); a swap there put a frame into the window
// surface that nothing presented, and a backend whose child surfaces show a
// buffer only when their parent commits (Wayland) ran out of buffers after a
// few such frames.
//
// Swaps are counted with the OpenGL framework's swap notification, presents at
// -[CALayerContext flush].
//
// Needs a display server (Xvfb for X11, a compositor for Wayland).
// Exit 2: no window system; otherwise the number of failures.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...) do { if (!(cond)) { fprintf(stderr, "FAIL %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); failures++; } } while (0)

static unsigned swaps, flushes;

static void swapped(CFNotificationCenterRef center, void *observer, CFStringRef name,
                    const void *object, CFDictionaryRef info) {
    swaps++;
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        Method m = class_getInstanceMethod(NSClassFromString(@"CALayerContext"), @selector(flush));
        if (m == NULL)
            return 2;
        IMP original = method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(id self) {
            flushes++;
            ((void (*)(id, SEL)) original)(self, @selector(flush));
        }));
        CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), NULL, swapped,
            CFSTR("CGLWindowDidSwapNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 320, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        // A view that hosts its layer is composited with OpenGL.
        NSView *content = [window contentView];
        [content setLayer: [CALayer layer]];
        [content setWantsLayer: YES];
        CALayer *box = [CALayer layer];
        box.frame = CGRectMake(20, 20, 100, 100);
        [content.layer addSublayer: box];

        [window makeKeyAndOrderFront: nil];
        spin(2);
        if (flushes == 0) {
            fprintf(stderr, "SKIP: the window's tree is never presented here\n");
            return 2;
        }

        swaps = flushes = 0;
        for (int i = 0; i < 20; i++) {
            [CATransaction begin];
            [CATransaction setDisableActions: YES];
            CGColorRef color = CGColorCreateGenericRGB(i % 2, 0, 1 - i % 2, 1);
            box.backgroundColor = color;
            CGColorRelease(color);
            [CATransaction commit];
            spin(0.1);
        }
        CHECK(flushes > 0, "no composite after 20 changes");
        CHECK(swaps <= flushes, "%u swaps for %u presents", swaps, flushes);

        [window close];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures;
}

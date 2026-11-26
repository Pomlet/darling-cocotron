// Copyright (C) 2026 Lubos Dolezel
// a window that redraws parts of itself; appkit-window-partial-present.sh compares what
// the window system shows with what was drawn after each step. A window presents only the pixels drawn
// since its last frame, so a part that was drawn over must not keep an older frame's pixels (with double
// buffering, the frame before last). Prints "win <title>" when shown and "STEP <n>" once each step is on
// screen; each step lasts two seconds.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

// The squares of each step, in the window's top-left pixels: blue, then green; a zero rect is absent.
static const NSRect steps[][2] = {
    {{{0, 0}, {0, 0}}, {{0, 0}, {0, 0}}},
    {{{20, 20}, {40, 40}}, {{0, 0}, {0, 0}}},
    {{{0, 0}, {0, 0}}, {{120, 80}, {30, 30}}},
    {{{60, 100}, {20, 20}}, {{120, 80}, {30, 30}}},
    {{{0, 0}, {0, 0}}, {{0, 0}, {0, 0}}},
};
enum { stepCount = sizeof(steps) / sizeof(steps[0]) };

@interface Pane : NSView {
@public
    int step;
}
@end

@implementation Pane
- (BOOL)isFlipped
{
    return YES;
}

- (void)drawRect:(NSRect)dirty
{
    [[NSColor colorWithDeviceRed:1 green:0 blue:0 alpha:1] set];
    NSRectFill(dirty);
    [[NSColor colorWithDeviceRed:0 green:0 blue:1 alpha:1] set];
    NSRectFill(NSIntersectionRect(steps[step][0], dirty));
    [[NSColor colorWithDeviceRed:0 green:1 blue:0 alpha:1] set];
    NSRectFill(NSIntersectionRect(steps[step][1], dirty));
}
@end

static void spin(double seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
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

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 150)
                                                       styleMask:NSWindowStyleMaskBorderless
                                                         backing:NSBackingStoreBuffered defer:NO];
        [window setTitle:@"partial-present"];
        NSRect screen = [[NSScreen mainScreen] frame];
        [window setFrameTopLeftPoint:NSMakePoint(40, NSMaxY(screen) - 30)];
        Pane *pane = [[Pane alloc] initWithFrame:NSMakeRect(0, 0, 200, 150)];
        [window setContentView:pane];
        [window orderFront:nil];
        spin(1);
        printf("win partial-present %d %d\n", 40, 30);

        for (int step = 0; step < stepCount; step++) {
            if (step > 0) {
                for (int i = 0; i < 2; i++) {
                    [pane setNeedsDisplayInRect:steps[step - 1][i]];
                    [pane setNeedsDisplayInRect:steps[step][i]];
                }
                pane->step = step;
            }
            spin(0.5);
            printf("STEP %d\n", step);
            fflush(stdout);
            spin(1.5);
        }
        [window close];
    }
    return 0;
}

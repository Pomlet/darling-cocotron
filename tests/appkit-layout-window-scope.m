// Copyright (C) 2026 Lubos Dolezel
// Pomlet guest test: layout inputs that change in one window (an animation moving plain
// autoresizing views, an invalidated intrinsic size) lay out that window again, not the others. A view
// moved into another window is laid out there. Views laid out with constraints inside plain
// autoresizing containers, and views that refer to a layout guide of such a container, are placed
// relative to the rest of the window, also after the containers moved; plain autoresizing views that
// no constraint refers to keep their frames.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    printf("FAIL line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface CountingView : NSView {
@public
    long reads;
    CGFloat width;
}
@end
@implementation CountingView
- (NSSize)intrinsicContentSize { reads++; return NSMakeSize(width, 18); }
@end

@interface Animator : NSObject {
@public
    NSView *moving;
    CountingView *invalidated;
    int ticks;
}
@end
@implementation Animator
- (void)tick:(NSTimer *)timer
{
    ++ticks;
    [moving setFrameOrigin:NSMakePoint(ticks % 20, 4)];
    [invalidated invalidateIntrinsicContentSize];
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

static NSWindow *makeWindow(CGFloat x)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(x, 100, 300, 200)
                                                   styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:NO];
    [window makeKeyAndOrderFront:nil];
    return window;
}

static CountingView *constrainedView(NSView *superview, CGFloat width)
{
    CountingView *view = [[CountingView alloc] initWithFrame:NSZeroRect];
    view->width = width;
    [view setTranslatesAutoresizingMaskIntoConstraints:NO];
    [superview addSubview:view];
    return view;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];

        NSWindow *first = makeWindow(100), *second = makeWindow(450);
        NSView *firstContent = [first contentView], *secondContent = [second contentView];

        // First window: a plain container with an animated plain subtree, and a constrained view.
        NSView *container = [[NSView alloc] initWithFrame:NSMakeRect(40, 30, 200, 100)];
        [firstContent addSubview:container];
        NSView *moving = [[NSView alloc] initWithFrame:NSMakeRect(0, 4, 20, 10)];
        [container addSubview:moving];
        [moving addSubview:[[NSView alloc] initWithFrame:NSMakeRect(1, 1, 5, 5)]];
        CountingView *animated = constrainedView(firstContent, 60);
        [[[animated leadingAnchor] constraintEqualToAnchor:[firstContent leadingAnchor] constant:10] setActive:YES];
        [[[animated topAnchor] constraintEqualToAnchor:[firstContent topAnchor] constant:10] setActive:YES];

        // A constrained view in the container, aligned with a view outside it.
        CountingView *marker = constrainedView(firstContent, 70);
        [[[marker leadingAnchor] constraintEqualToAnchor:[firstContent leadingAnchor] constant:15] setActive:YES];
        [[[marker bottomAnchor] constraintEqualToAnchor:[firstContent bottomAnchor] constant:-5] setActive:YES];
        CountingView *nested = constrainedView(container, 30);
        [[[nested leadingAnchor] constraintEqualToAnchor:[marker trailingAnchor] constant:3] setActive:YES];
        [[[nested topAnchor] constraintEqualToAnchor:[container topAnchor] constant:7] setActive:YES];

        // A layout guide of a plain view, and a view that refers to it.
        NSView *guideOwner = [[NSView alloc] initWithFrame:NSMakeRect(150, 140, 100, 40)];
        [firstContent addSubview:guideOwner];
        NSLayoutGuide *guide = [[NSLayoutGuide alloc] init];
        [guideOwner addLayoutGuide:guide];
        [[[guide leadingAnchor] constraintEqualToAnchor:[guideOwner leadingAnchor] constant:12] setActive:YES];
        [[[guide topAnchor] constraintEqualToAnchor:[guideOwner topAnchor]] setActive:YES];
        [[[guide widthAnchor] constraintEqualToConstant:20] setActive:YES];
        [[[guide heightAnchor] constraintEqualToConstant:20] setActive:YES];
        CountingView *guided = constrainedView(firstContent, 25);
        [[[guided leadingAnchor] constraintEqualToAnchor:[guide trailingAnchor]] setActive:YES];
        [[[guided topAnchor] constraintEqualToAnchor:[firstContent topAnchor] constant:40] setActive:YES];

        // Second window: a constrained view.
        CountingView *still = constrainedView(secondContent, 80);
        [[[still leadingAnchor] constraintEqualToAnchor:[secondContent leadingAnchor] constant:20] setActive:YES];
        [[[still topAnchor] constraintEqualToAnchor:[secondContent topAnchor] constant:20] setActive:YES];

        spin(0.4);
        CHECK(NSEqualRects([animated frame], NSMakeRect(10, 172, 60, 18)));
        CHECK(NSEqualRects([still frame], NSMakeRect(20, 162, 80, 18)));
        CHECK(NSEqualRects([nested frame], NSMakeRect(15 + 70 + 3 - 40, 100 - 7 - 18, 30, 18)));
        CHECK(NSEqualRects([guided frame], NSMakeRect(150 + 12 + 20, 200 - 40 - 18, 25, 18)));
        CHECK(NSEqualRects([moving frame], NSMakeRect(0, 4, 20, 10)));
        CHECK(NSEqualRects([container frame], NSMakeRect(40, 30, 200, 100)));

        // An animation in the first window lays out that window only.
        Animator *animator = [[Animator alloc] init];
        animator->moving = moving;
        animator->invalidated = animated;
        NSTimer *timer = [NSTimer timerWithTimeInterval:0.02 target:animator selector:@selector(tick:) userInfo:nil repeats:YES];
        [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
        animated->reads = 0;
        still->reads = 0;
        spin(0.5);
        [timer invalidate];
        printf("ticks %d, reads in the animated window %ld, in the other window %ld\n", animator->ticks, animated->reads,
               still->reads);
        CHECK(animator->ticks >= 5);
        CHECK(animated->reads >= 5);
        CHECK(still->reads == 0);
        CHECK(NSMinY([moving frame]) == 4 && NSWidth([moving frame]) == 20);

        // The constrained views in a moved container keep their place in the window.
        [container setFrameOrigin:NSMakePoint(60, 50)];
        [guideOwner setFrameOrigin:NSMakePoint(130, 140)];
        spin(0.2);
        CHECK(NSEqualRects([nested frame], NSMakeRect(15 + 70 + 3 - 60, 100 - 7 - 18, 30, 18)));
        CHECK(NSEqualRects([guided frame], NSMakeRect(130 + 12 + 20, 200 - 40 - 18, 25, 18)));

        // The second window still lays out its own changes.
        still->width = 90;
        [still invalidateIntrinsicContentSize];
        spin(0.2);
        CHECK(NSWidth([still frame]) == 90);

        // A view moved from the first window into the second is laid out there.
        [animated removeFromSuperview];
        [secondContent addSubview:animated];
        [[[animated leadingAnchor] constraintEqualToAnchor:[still trailingAnchor] constant:5] setActive:YES];
        [[[animated topAnchor] constraintEqualToAnchor:[still topAnchor]] setActive:YES];
        spin(0.2);
        CHECK(NSEqualRects([animated frame], NSMakeRect(20 + 90 + 5, 162, 60, 18)));
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}

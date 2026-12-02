// Copyright (C) 2026 Lubos Dolezel
// Pomlet guest test: moving plain autoresizing views that no constraint, layout guide or
// constrained descendant depends on (an animation) does not lay the window out again. Moving a view that
// a constraint refers to, or that holds a constrained view, does; so does a move after a new constraint
// starts referring to the moved view, and a resize of a plain view.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    printf("FAIL line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface CountingView : NSView {
@public
    long reads;
}
@end
@implementation CountingView
- (NSSize)intrinsicContentSize { reads++; return NSMakeSize(40, 18); }
@end

@interface LayingOutView : NSView {
@public
    long layouts;
}
@end
@implementation LayingOutView
- (void)layout { layouts++; [super layout]; }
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

static CountingView *constrainedView(NSView *superview)
{
    CountingView *view = [[CountingView alloc] initWithFrame:NSZeroRect];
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

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered defer:NO];
        [window makeKeyAndOrderFront:nil];
        NSView *content = [window contentView];

        // A plain subtree nothing depends on, a plain view a constraint refers to, and a plain container
        // of a constrained view.
        LayingOutView *plain = [[LayingOutView alloc] initWithFrame:NSMakeRect(0, 0, 20, 10)];
        [content addSubview:plain];
        [plain addSubview:[[NSView alloc] initWithFrame:NSMakeRect(1, 1, 5, 5)]];
        NSView *anchor = [[NSView alloc] initWithFrame:NSMakeRect(100, 20, 30, 30)];
        [content addSubview:anchor];
        CountingView *follower = constrainedView(content);
        [[[follower leadingAnchor] constraintEqualToAnchor:[anchor trailingAnchor] constant:5] setActive:YES];
        [[[follower topAnchor] constraintEqualToAnchor:[content topAnchor] constant:10] setActive:YES];
        NSView *container = [[NSView alloc] initWithFrame:NSMakeRect(10, 100, 100, 50)];
        [content addSubview:container];
        CountingView *nested = constrainedView(container);
        [[[nested leadingAnchor] constraintEqualToAnchor:[content leadingAnchor] constant:50] setActive:YES];
        [[[nested topAnchor] constraintEqualToAnchor:[container topAnchor] constant:4] setActive:YES];

        spin(0.3);
        CHECK(NSMinX([follower frame]) == 135);
        CHECK(NSEqualRects([nested frame], NSMakeRect(40, 50 - 4 - 18, 40, 18)));

        // Moving the plain subtree lays out nothing.
        follower->reads = 0;
        plain->layouts = 0;
        for (int tick = 1; tick <= 10; ++tick) {
            [plain setFrameOrigin:NSMakePoint(tick * 3, tick)];
            spin(0.03);
        }
        printf("reads while moving a plain view %ld\n", follower->reads);
        CHECK(follower->reads == 0);
        CHECK(plain->layouts == 0);
        CHECK(NSEqualRects([plain frame], NSMakeRect(30, 10, 20, 10)));

        // Moving the view a constraint refers to moves its follower.
        [anchor setFrameOrigin:NSMakePoint(120, 20)];
        spin(0.1);
        CHECK(NSMinX([follower frame]) == 155);

        // Moving the container of a constrained view keeps that view in its place in the window.
        [container setFrameOrigin:NSMakePoint(30, 100)];
        spin(0.1);
        CHECK(NSMinX([nested frame]) == 20);

        // Once a constraint refers to the plain view, its moves are laid out.
        CountingView *second = constrainedView(content);
        [[[second leadingAnchor] constraintEqualToAnchor:[plain trailingAnchor]] setActive:YES];
        [[[second topAnchor] constraintEqualToAnchor:[content topAnchor] constant:60] setActive:YES];
        spin(0.1);
        CHECK(NSMinX([second frame]) == 50);
        [plain setFrameOrigin:NSMakePoint(0, 10)];
        spin(0.1);
        CHECK(NSMinX([second frame]) == 20);

        // A resized plain view is laid out.
        NSView *other = [[LayingOutView alloc] initWithFrame:NSMakeRect(200, 150, 20, 20)];
        [content addSubview:other];
        spin(0.1);
        ((LayingOutView *)other)->layouts = 0;
        [other setFrameSize:NSMakeSize(25, 20)];
        spin(0.1);
        CHECK(((LayingOutView *)other)->layouts == 1);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}

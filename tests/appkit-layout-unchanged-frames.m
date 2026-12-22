// Copyright (C) 2026 Lubos Dolezel
// Pomlet contract: a layout pass sets the frame only of views whose frame it changes. A view
// that rebuilds its subviews whenever its frame is set (as some third-party views do) changes the view tree,
// which makes the next display cycle lay the window out again; setting the unchanged frames once more
// rebuilt the subviews again, and the window was laid out and redrawn on every cycle while it was idle.
// A changed constraint still sets the frames it moves.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

static long sizeSets, originSets, draws;

@interface RebuildingView : NSView {
@public
    NSView *_child;
}
@end
@implementation RebuildingView
- (void)rebuild
{
    [_child removeFromSuperview];
    [_child release];
    _child = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    [self addSubview:_child];
}
- (void)setFrameOrigin:(NSPoint)origin { originSets++; [super setFrameOrigin:origin]; }
- (void)setFrameSize:(NSSize)size { sizeSets++; [super setFrameSize:size]; [self rebuild]; }
- (void)drawRect:(NSRect)rect { draws++; [[NSColor grayColor] set]; NSRectFill(rect); }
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

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered defer:NO];
        NSView *content = [window contentView];
        RebuildingView *view = [[RebuildingView alloc] initWithFrame:NSZeroRect];
        [view setTranslatesAutoresizingMaskIntoConstraints:NO];
        [content addSubview:view];
        NSLayoutConstraint *leading = [[view leadingAnchor] constraintEqualToAnchor:[content leadingAnchor] constant:20];
        NSLayoutConstraint *width = [[view widthAnchor] constraintEqualToConstant:100];
        [leading setActive:YES];
        [width setActive:YES];
        [[[view topAnchor] constraintEqualToAnchor:[content topAnchor] constant:10] setActive:YES];
        [[[view heightAnchor] constraintEqualToConstant:50] setActive:YES];

        [window orderFront:nil];
        spin(0.5);
        CHECK(NSEqualRects([view frame], NSMakeRect(20, 140, 100, 50)));

        // Idle: the subviews rebuilt by the first pass do not lead to more passes that set the frame.
        sizeSets = originSets = draws = 0;
        spin(0.5);
        fprintf(stderr, "idle: %ld size sets, %ld origin sets, %ld draws\n", sizeSets, originSets, draws);
        CHECK(sizeSets == 0);
        CHECK(originSets == 0);
        CHECK(draws == 0);

        // A layout pass over an unchanged tree sets no frame.
        [content setNeedsLayout:YES];
        [content layoutSubtreeIfNeeded];
        CHECK(sizeSets == 0);

        // A moved view is placed again; its size, unchanged, is still passed along with the origin.
        [leading setConstant:40];
        spin(0.3);
        CHECK(NSEqualRects([view frame], NSMakeRect(40, 140, 100, 50)));
        CHECK(originSets >= 1);

        sizeSets = 0;
        [width setConstant:120];
        spin(0.3);
        CHECK(NSEqualRects([view frame], NSMakeRect(40, 140, 120, 50)));
        CHECK(sizeSets >= 1);

        sizeSets = originSets = 0;
        spin(0.5);
        CHECK(sizeSets == 0);
        CHECK(originSets == 0);
    }
    printf("%s\n", failures ? "FAILED" : "PASS");
    return failures != 0;
}

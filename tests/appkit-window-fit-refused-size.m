// Copyright (C) 2026 Lubos Dolezel
// Pomlet contract: a window whose constraints ask for a size the window system does not give
// (a window taller than the screen) asks for it once. Asking again on every display cycle got the same
// answer and resized the views each time; views that rebuild their subviews when resized then asked for
// yet another fit, and the idle window was resized and redrawn forever. A changed constraint is still fitted.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

static long requests, sizeSets;
static const CGFloat tallest = 250;

@interface RebuildingView : NSView {
    NSView *_child;
}
@end
@implementation RebuildingView
- (void)setFrameSize:(NSSize)size
{
    sizeSets++;
    [super setFrameSize:size];
    [_child removeFromSuperview];
    [_child release];
    _child = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    [self addSubview:_child];
}
@end

// The window's handler for what its platform window reports (CGWindowPrivate.h).
@interface NSWindow (PlatformReports)
- (void)platformWindow:(id)window frameChanged:(NSRect)frame didSize:(BOOL)didSize;
@end

// Stands in for a window system that keeps windows within a screen: a requested content height above
// `tallest` is answered on the next turn of the run loop with `tallest`, as a configure event would be,
// and so is any size the real window system reports.
@interface CappedWindow : NSWindow
@end
@implementation CappedWindow
- (NSRect)capped:(NSRect)frame
{
    NSRect content = [self contentRectForFrameRect:frame];
    CGFloat over = NSHeight(content) - tallest;
    if (over <= 0)
        return frame;
    content.size.height = tallest;
    content.origin.y += over;
    return [self frameRectForContentRect:content];
}
- (void)setFrame:(NSRect)frame display:(BOOL)display animate:(BOOL)animate
{
    requests++;
    [super setFrame:frame display:display animate:animate];
    if (!NSEqualRects([self capped:frame], frame))
        [self performSelector:@selector(answer) withObject:nil afterDelay:0];
}
- (void)answer
{
    [super setFrame:[self capped:[self frame]] display:YES animate:NO];
}
- (void)platformWindow:(id)window frameChanged:(NSRect)frame didSize:(BOOL)didSize
{
    [super platformWindow:window frameChanged:[self capped:frame] didSize:didSize];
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

static CGFloat contentHeight(NSWindow *window)
{
    return NSHeight([window contentRectForFrameRect:[window frame]]);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];

        NSWindow *window = [[CappedWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                           styleMask:NSWindowStyleMaskTitled
                                                             backing:NSBackingStoreBuffered defer:NO];
        NSView *content = [window contentView];
        RebuildingView *view = [[RebuildingView alloc] initWithFrame:NSZeroRect];
        [view setTranslatesAutoresizingMaskIntoConstraints:NO];
        [content addSubview:view];
        [[[view leadingAnchor] constraintEqualToAnchor:[content leadingAnchor]] setActive:YES];
        [[[view trailingAnchor] constraintEqualToAnchor:[content trailingAnchor]] setActive:YES];
        [[[view topAnchor] constraintEqualToAnchor:[content topAnchor]] setActive:YES];
        [[[view bottomAnchor] constraintEqualToAnchor:[content bottomAnchor]] setActive:YES];
        NSLayoutConstraint *height = [[view heightAnchor] constraintEqualToConstant:300];
        [height setActive:YES];

        // The constraints ask for 300 points; the window system answers with 250.
        [window orderFront:nil];
        spin(0.5);
        CHECK(contentHeight(window) == tallest);
        CHECK(requests >= 1);

        requests = sizeSets = 0;
        spin(1);
        fprintf(stderr, "idle: %ld frame requests, %ld view resizes\n", requests, sizeSets);
        CHECK(requests == 0);
        CHECK(sizeSets <= 1);

        // A size the window system gives is still fitted.
        [height setConstant:220];
        spin(0.5);
        CHECK(contentHeight(window) == 220);

        // So is a refused one after the constraints change back.
        requests = 0;
        [height setConstant:400];
        spin(0.5);
        fprintf(stderr, "refused again: %ld frame requests, content height %g\n", requests, contentHeight(window));
        CHECK(requests >= 1);
        CHECK(contentHeight(window) == tallest);
        requests = 0;
        spin(0.5);
        CHECK(requests == 0);
    }
    printf("%s\n", failures ? "FAILED" : "PASS");
    return failures != 0;
}

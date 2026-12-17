// CFLAGS: -framework Foundation -framework AppKit
//
// NSSplitViewDelegate hooks for sizing and dragging, from their documentation: a subview for which
// -splitView:shouldAdjustSizeOfSubview: returns NO keeps its size while a frame-based split view resizes, the others
// taking up the change; -splitView:effectiveRect:forDrawnRect:ofDividerAtIndex: sets where the mouse grabs a divider,
// and -splitView:additionalEffectiveRectOfDividerAtIndex: adds another place that grabs it.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface Delegate : NSObject <NSSplitViewDelegate> {
@public
    NSView *kept;
    CGFloat grow;
    NSRect additional;
}
@end

@implementation Delegate
- (BOOL) splitView: (NSSplitView *) split shouldAdjustSizeOfSubview: (NSView *) view {
    return view != kept;
}

- (NSRect) splitView: (NSSplitView *) split
         effectiveRect: (NSRect) proposed
          forDrawnRect: (NSRect) drawn
      ofDividerAtIndex: (NSInteger) index
{
    return NSInsetRect(proposed, -grow, 0);
}

- (NSRect) splitView: (NSSplitView *) split additionalEffectiveRectOfDividerAtIndex: (NSInteger) index {
    return index == 0 ? additional : NSZeroRect;
}
@end

static NSWindow *window;

static NSSplitView *makeSplit(id delegate) {
    [window close];
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 100)
                                         styleMask: NSWindowStyleMaskBorderless
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
    [window setReleasedWhenClosed: NO];
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
    [split setVertical: YES];
    [split setDividerStyle: NSSplitViewDividerStyleThin];
    CGFloat lengths[] = { 60, 100, 138 };
    for (int i = 0; i < 3; i++)
        [split addSubview: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, lengths[i], 100)] autorelease]];
    [split setDelegate: delegate];
    [split adjustSubviews];
    [[window contentView] addSubview: split];
    [window orderFront: nil];
    return split;
}

static CGFloat width(NSSplitView *split, int index) {
    return NSWidth([[[split subviews] objectAtIndex: index] frame]);
}

static NSEvent *mouse(NSEventType type, CGFloat x) {
    return [NSEvent mouseEventWithType: type
                              location: NSMakePoint(x, 50)
                         modifierFlags: 0
                             timestamp: [[NSProcessInfo processInfo] systemUptime]
                          windowNumber: [window windowNumber]
                               context: nil
                           eventNumber: 0
                            clickCount: 1
                              pressure: 1];
}

// Presses at x, drags 20 points right and lets go
static void drag(CGFloat x) {
    [NSApp postEvent: mouse(NSEventTypeLeftMouseDragged, x + 20) atStart: NO];
    [NSApp postEvent: mouse(NSEventTypeLeftMouseUp, x + 20) atStart: NO];
    [window sendEvent: mouse(NSEventTypeLeftMouseDown, x)];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Delegate *delegate = [[[Delegate alloc] init] autorelease];

        NSSplitView *split = makeSplit(nil);
        [split setFrameSize: NSMakeSize(400, 100)];
        CHECK(width(split, 0) != 60, "without a delegate the first subview resizes too (%g)", width(split, 0));

        split = makeSplit(delegate);
        delegate->kept = [[split subviews] objectAtIndex: 0];
        [split setFrameSize: NSMakeSize(400, 100)];
        CHECK(width(split, 0) == 60, "the kept subview is %g wide, expected 60", width(split, 0));
        CHECK(width(split, 1) + width(split, 2) == 338, "the others take the rest: %g + %g", width(split, 1),
              width(split, 2));
        CHECK(width(split, 1) > 100 && width(split, 2) > 138, "the others both grow: %g, %g", width(split, 1),
              width(split, 2));

        // Larger than the split view: the kept subview gives way so the layout stays valid
        [split setFrameSize: NSMakeSize(50, 100)];
        CHECK(width(split, 0) + width(split, 1) + width(split, 2) == 48, "subviews fill a split view too small to keep "
              "the first one: %g, %g, %g", width(split, 0), width(split, 1), width(split, 2));

        // The divider after the first subview is drawn from x 60 to 61
        delegate->kept = nil;
        split = makeSplit(nil);
        drag(64);
        CHECK(width(split, 0) == 60, "a press beside the drawn divider moved it to %g", width(split, 0));

        split = makeSplit(delegate);
        delegate->grow = 5;
        drag(64);
        CHECK(width(split, 0) > 60, "a press in the widened divider left it at %g", width(split, 0));

        split = makeSplit(delegate);
        delegate->grow = 0;
        delegate->additional = NSMakeRect(20, 40, 10, 20);
        drag(25);
        CHECK(width(split, 0) != 60, "a press in the additional rect left the divider at %g", width(split, 0));
        [window close];
    }
    printf(failures ? "FAIL (%d)\n" : "SPLIT VIEW DELEGATE SIZING PASS\n", failures);
    return failures != 0;
}

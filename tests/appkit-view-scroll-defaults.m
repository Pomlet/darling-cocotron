// CFLAGS: -framework Foundation -framework AppKit
//
// Documented NSView scrolling defaults: -adjustScroll: returns the proposed rectangle, and NSClipView asks its
// document view through it during user scrolling (a scroller) but not in -scrollToPoint:
// (https://developer.apple.com/documentation/appkit/nsview/adjustscroll(_:)). A clip view inside a plain view scrolls
// (-reflectScrolledClipView: does nothing outside NSScrollView). -[NSApplication makeWindowsPerform:inOrder:] returns
// the first window answering non-nil, front to back among on-screen windows when inOrder is YES.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface SnappingView : NSView {
@public
    int adjusted;
}
@end

@implementation SnappingView
- (BOOL) isFlipped {
    return YES;
}

// Rows are 40 points high; scrolling stops at a row's top
- (NSRect) adjustScroll: (NSRect) proposed {
    adjusted++;
    proposed.origin.y = floor(proposed.origin.y / 40) * 40;
    return proposed;
}
@end

@interface PickWindow : NSWindow {
@public
    BOOL answers;
}
@end

@implementation PickWindow
- (id) pick {
    return answers ? self : nil;
}
@end

static PickWindow *makeWindow(NSRect frame) {
    PickWindow *window = [[PickWindow alloc] initWithContentRect: frame
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
    [window setReleasedWhenClosed: NO];
    return window;
}

static void spin(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSView *plain = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        NSRect rect = NSMakeRect(1, 2, 3, 4);
        CHECK(NSEqualRects([plain adjustScroll: rect], rect), "adjustScroll: changed the rectangle to %s",
              [NSStringFromRect([plain adjustScroll: rect]) UTF8String]);

        NSClipView *loose = [[[NSClipView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [loose setDocumentView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 500)] autorelease]];
        [plain addSubview: loose];
        [plain scrollClipView: loose toPoint: NSMakePoint(0, 50)];
        CHECK([loose bounds].origin.y == 50, "a clip view in a plain view scrolled to %g", [loose bounds].origin.y);

        PickWindow *window = makeWindow(NSMakeRect(100, 100, 200, 100));
        NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        [scroll setHasVerticalScroller: YES];
        SnappingView *document = [[[SnappingView alloc] initWithFrame: NSMakeRect(0, 0, 180, 1000)] autorelease];
        [scroll setDocumentView: document];
        [[window contentView] addSubview: scroll];
        NSClipView *clip = [scroll contentView];
        CGFloat range = NSHeight([document frame]) - NSHeight([clip bounds]);

        [clip scrollToPoint: NSMakePoint(0, 333)];
        CHECK([clip bounds].origin.y == 333 && document->adjusted == 0, "scrollToPoint: went to %g, adjusted %d times",
              [clip bounds].origin.y, document->adjusted);

        NSScroller *scroller = [scroll verticalScroller];
        [scroller setDoubleValue: 130 / range];
        [scroller sendAction: [scroller action] to: [scroller target]];
        CHECK(document->adjusted > 0, "dragging the scroller did not ask the document view to adjust");
        CHECK([clip bounds].origin.y == 120, "the scroller scrolled to %g, not the row at 120", [clip bounds].origin.y);

        PickWindow *back = makeWindow(NSMakeRect(150, 150, 100, 100));
        PickWindow *hidden = makeWindow(NSMakeRect(200, 200, 100, 100));
        window->answers = back->answers = hidden->answers = YES;
        [back orderFront: nil];
        [window orderFront: nil];
        spin();
        CHECK([NSApp makeWindowsPerform: @selector(pick) inOrder: YES] == window,
              "in order, the front window does not answer first");
        window->answers = NO;
        CHECK([NSApp makeWindowsPerform: @selector(pick) inOrder: YES] == back, "in order, the window behind is skipped");
        back->answers = NO;
        CHECK([NSApp makeWindowsPerform: @selector(pick) inOrder: YES] == nil, "in order, an ordered-out window answered");
        CHECK([NSApp makeWindowsPerform: @selector(pick) inOrder: NO] == hidden, "out of order, the ordered-out window "
              "was not asked");
        [window close];
        [back close];
        [hidden close];
    }
    printf(failures ? "FAIL (%d)\n" : "VIEW SCROLL DEFAULTS PASS\n", failures);
    return failures != 0;
}

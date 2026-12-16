// Copyright (C) 2026 Lubos Dolezel
//
// A view that wants -updateLayer may ask, from -updateLayer, for its layer's ordinary contents with
// -displayLayer:. The view then draws them with -drawRect: once, in the same display, instead of being displayed
// again (which updated the layer again without end). Outside -updateLayer, -displayLayer: displays the view.
// Needs a display. No ARC.
#import <AppKit/AppKit.h>
#import <QuartzCore/CALayer.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface ContentLayerView : NSView {
@public
    unsigned updates;
    unsigned draws;
}
@end

@implementation ContentLayerView
- (BOOL) wantsUpdateLayer {
    return YES;
}

- (void) updateLayer {
    // A runaway update fails instead of exhausting the stack
    if (++updates > 8)
        return;
    [self displayLayer: [self layer]];
}

- (void) drawRect: (NSRect) rect {
    ++draws;
    [[NSColor redColor] set];
    NSRectFill([self bounds]);
}
@end

int main(void) {
    alarm(20);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *parent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        ContentLayerView *view = [[[ContentLayerView alloc] initWithFrame: NSMakeRect(10, 10, 50, 50)] autorelease];

        [[window contentView] addSubview: parent];
        [parent addSubview: view];
        [parent setWantsLayer: YES];
        [view display];
        CHECK(view->updates == 1);
        CHECK(view->draws == 1);

        view->updates = view->draws = 0;
        [view displayLayer: [view layer]];
        CHECK(view->updates == 1 && view->draws == 1);

        [window release];
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

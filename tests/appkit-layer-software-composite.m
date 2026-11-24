// Copyright (C) 2026 Lubos Dolezel
//
// Darling only (it reads the window's backing bitmap and the views' layer contexts): a tree of
// layer-backed views is drawn into the window's own bitmap by a software layer context, over what
// the views under it drew, and gets no native child window. A partly transparent layer is blended
// once, however often it is redisplayed. A view inside the tree that is displayed on its own shows
// at once, a flipped root keeps its top at the top, and a change to a layer that no view display
// made asks the root to display once. A view that hosts its layer (-setLayer:) keeps the GL renderer.
// Needs a display server for the window's bitmap; prints SKIP without one. No ARC.
#import <AppKit/AppKit.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CATransaction.h>
#include <stdio.h>
#include <stdlib.h>

@interface NSView (SoftwareLayerTarget)
- (void) layerContextNeedsDisplay: (CALayerContext *) context;
@end

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface Probe : NSView {
@public
    NSColor *fill;
    NSColor *topFill;
    BOOL opaque, flipped;
    unsigned requests;
}
- (id) layerContext;
@end

@implementation Probe
- (id) layerContext {
    return _layerContext;
}

- (void) layerContextNeedsDisplay: (CALayerContext *) context {
    ++requests;
    [super layerContextNeedsDisplay: context];
}

- (BOOL) isOpaque {
    return opaque;
}

- (BOOL) isFlipped {
    return flipped;
}

- (void) drawRect: (NSRect) rect {
    NSRect bounds = [self bounds];

    [fill set];
    NSRectFillUsingOperation(bounds, NSCompositingOperationSourceOver);
    if (topFill != nil) {
        NSRect top = NSMakeRect(0, flipped ? 0 : NSHeight(bounds) / 2, NSWidth(bounds), NSHeight(bounds) / 2);
        [topFill set];
        NSRectFill(top);
    }
}
@end

static Probe *probe(NSRect frame, NSColor *fill) {
    Probe *view = [[[Probe alloc] initWithFrame: frame] autorelease];
    view->fill = [fill retain];
    return view;
}

static NSWindow *window;

// The window's pixel at a point in window coordinates (y up), as 0xRRGGBB.
static unsigned pixelAt(CGFloat x, CGFloat y) {
    CGImageRef image = CGBitmapContextCreateImage([[window graphicsContext] graphicsPort]);
    if (image == NULL)
        return 0xffffffff;

    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    CGFloat scale = width / NSWidth([window frame]);
    unsigned char rgba[4] = {0};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef one = CGBitmapContextCreate(rgba, 1, 1, 8, 4, rgb,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);
    CGContextDrawImage(one, CGRectMake(-floor(x * scale), -floor(y * scale), width, height), image);
    CGContextRelease(one);
    CGImageRelease(image);
    return (rgba[0] << 16) | (rgba[1] << 8) | rgba[2];
}

static BOOL near(unsigned pixel, unsigned expected) {
    for (int shift = 0; shift <= 16; shift += 8) {
        int a = (pixel >> shift) & 0xff, b = (expected >> shift) & 0xff;
        if (abs(a - b) > 3)
            return NO;
    }
    return YES;
}

#define CHECK_PIXEL(x, y, expected) do { unsigned p = pixelAt(x, y); if (!near(p, expected)) { \
    fprintf(stderr, "failed line %d: pixel %g,%g is %06x, expected %06x\n", __LINE__, \
            (double) (x), (double) (y), p, (unsigned) (expected)); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                             styleMask: NSWindowStyleMaskBorderless
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        if ([[window graphicsContext] graphicsPort] == NULL) {
            puts("SKIP: no window bitmap");
            return 0;
        }

        Probe *content = probe(NSMakeRect(0, 0, 200, 200), [NSColor blueColor]);
        content->opaque = YES;
        [window setContentView: content];

        Probe *root = probe(NSMakeRect(20, 20, 80, 80), [[NSColor redColor] colorWithAlphaComponent: 0.5]);
        [root setWantsLayer: YES];
        [content addSubview: root];
        Probe *inner = probe(NSMakeRect(10, 10, 20, 20), [NSColor greenColor]);
        inner->opaque = YES;
        [root addSubview: inner];

        CHECK([[root layerContext] isSoftware] && [inner layerContext] == nil);
        CHECK([[[root layerContext] layer] isEqual: [root layer]]);

        [content display];
        CHECK_PIXEL(10, 10, 0x0000ff);
        CHECK_PIXEL(80, 80, 0x800080);
        CHECK_PIXEL(40, 40, 0x00ff00);

        // Redisplaying the transparent layer blends it onto a background drawn again.
        for (int i = 0; i < 3; i++) {
            [root setNeedsDisplay: YES];
            [content displayIfNeeded];
        }
        CHECK_PIXEL(80, 80, 0x800080);

        // An opaque view inside the tree is displayed through its root.
        inner->fill = [[NSColor yellowColor] retain];
        [inner display];
        CHECK_PIXEL(40, 40, 0xffff00);
        CHECK_PIXEL(80, 80, 0x800080);

        Probe *flippedRoot = probe(NSMakeRect(120, 20, 60, 60), [NSColor blackColor]);
        flippedRoot->flipped = YES;
        flippedRoot->topFill = [[NSColor whiteColor] retain];
        [flippedRoot setWantsLayer: YES];
        [content addSubview: flippedRoot];
        [content display];
        CHECK([[flippedRoot layerContext] isSoftware]);
        CHECK_PIXEL(150, 70, 0xffffff);
        CHECK_PIXEL(150, 30, 0x000000);

        // A layer change outside a view display asks for the tree to be displayed, once; the
        // displays themselves ask for nothing more.
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
        [content displayIfNeeded];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
        unsigned requests = root->requests;
        [CATransaction begin];
        [CATransaction setDisableActions: YES];
        CGColorRef white = CGColorCreateGenericRGB(1, 1, 1, 1);
        [[inner layer] setBackgroundColor: white];
        CGColorRelease(white);
        [CATransaction commit];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
        CHECK(root->requests == requests + 1);
        [content displayIfNeeded];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
        CHECK(root->requests == requests + 1);

        Probe *host = probe(NSMakeRect(20, 120, 40, 40), [NSColor clearColor]);
        [host setLayer: [CALayer layer]];
        [host setWantsLayer: YES];
        [content addSubview: host];
        CHECK(![[host layerContext] isSoftware]);

        [window release];
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

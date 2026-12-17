// CFLAGS: -framework Foundation -framework AppKit
//
// NSGradient's radial drawing, per its documentation: -drawInRect:relativeCenterPosition: goes from the centre of the
// rectangle (radius 0) out to the smallest circle around the moved centre that covers the rectangle, clipped to it;
// -drawFromCenter:radius:toCenter:radius:options: and -drawFromPoint:toPoint:options: paint beyond their ends only
// with NSGradientDrawsBeforeStartingLocation / NSGradientDrawsAfterEndingLocation.
// https://developer.apple.com/documentation/appkit/nsgradient/draw(in:relativecenterposition:)-3a83
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

static NSBitmapImageRep *canvas;

static void begin(void) {
    canvas = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                      pixelsWide: 120
                                                      pixelsHigh: 120
                                                   bitsPerSample: 8
                                                 samplesPerPixel: 4
                                                        hasAlpha: YES
                                                        isPlanar: NO
                                                  colorSpaceName: NSDeviceRGBColorSpace
                                                     bytesPerRow: 0
                                                    bitsPerPixel: 0] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: canvas]];
    [[NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1] set];
    NSRectFill(NSMakeRect(0, 0, 120, 120));
}

static void end(void) {
    [[NSGraphicsContext currentContext] flushGraphics];
    [NSGraphicsContext restoreGraphicsState];
}

// Pixel at x, y counted from the bottom left
static NSColor *at(int x, int y) {
    return [[canvas colorAtX: x y: 119 - y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
}

static BOOL untouched(int x, int y) {
    NSColor *color = at(x, y);
    return [color redComponent] > 0.9 && [color greenComponent] < 0.1;
}

static CGFloat grey(int x, int y) {
    return [at(x, y) greenComponent];
}

// Painted in the starting colour, black
static BOOL dark(int x, int y) {
    return !untouched(x, y) && grey(x, y) < 0.1;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSGradient *gradient = [[[NSGradient alloc] initWithStartingColor: [NSColor colorWithDeviceWhite: 0 alpha: 1]
                                                              endingColor: [NSColor colorWithDeviceWhite: 1 alpha: 1]]
                autorelease];

        begin();
        [gradient drawInRect: NSMakeRect(10, 10, 100, 100) relativeCenterPosition: NSZeroPoint];
        end();
        CHECK(dark(60, 60), "the centre is %g, not the starting colour", grey(60, 60));
        CHECK(grey(11, 11) > 0.9 && grey(108, 108) > 0.9, "the corners are %g and %g, not the ending colour",
              grey(11, 11), grey(108, 108));
        CHECK(grey(60, 11) > 0.5 && grey(60, 11) < 0.9, "the middle of the bottom edge is %g", grey(60, 11));
        CHECK(untouched(5, 60) && untouched(115, 60), "the gradient leaked out of its rectangle");

        // The end circle centred on the top-right corner: that corner is lighter than the bottom-left one
        begin();
        [gradient drawInRect: NSMakeRect(10, 10, 100, 100) relativeCenterPosition: NSMakePoint(1, 1)];
        end();
        CHECK(dark(60, 60), "with a moved end circle the centre is %g", grey(60, 60));
        CHECK(grey(11, 11) > grey(108, 108), "bottom left %g, top right %g", grey(11, 11), grey(108, 108));

        begin();
        NSBezierPath *oval = [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(10, 10, 100, 100)];
        [gradient drawInBezierPath: oval relativeCenterPosition: NSZeroPoint];
        end();
        CHECK(dark(60, 60) && untouched(12, 12), "the oval is %g in the middle, its corner %s", grey(60, 60),
              untouched(12, 12) ? "clear" : "painted");

        begin();
        [gradient drawFromCenter: NSMakePoint(60, 60) radius: 20 toCenter: NSMakePoint(60, 60) radius: 40 options: 0];
        end();
        CHECK(untouched(60, 60) && untouched(60, 110), "without options the inside and outside were painted");
        CHECK(!untouched(60, 90), "the ring was not painted");

        begin();
        [gradient drawFromCenter: NSMakePoint(60, 60) radius: 20 toCenter: NSMakePoint(60, 60) radius: 40
                         options: NSGradientDrawsBeforeStartingLocation | NSGradientDrawsAfterEndingLocation];
        end();
        CHECK(dark(60, 60) && grey(60, 110) > 0.9, "extended, the inside is %g and the outside %g",
              grey(60, 60), grey(60, 110));

        begin();
        [gradient drawFromPoint: NSMakePoint(40, 0) toPoint: NSMakePoint(80, 0) options: 0];
        end();
        CHECK(untouched(20, 60) && untouched(100, 60) && !untouched(60, 60), "an axial gradient without options "
              "painted beyond its ends");

        begin();
        [gradient drawFromPoint: NSMakePoint(40, 0) toPoint: NSMakePoint(80, 0)
                        options: NSGradientDrawsBeforeStartingLocation | NSGradientDrawsAfterEndingLocation];
        end();
        CHECK(dark(20, 60) && grey(100, 60) > 0.9, "an extended axial gradient is %g before and %g after",
              grey(20, 60), grey(100, 60));
    }
    printf(failures ? "FAIL (%d)\n" : "GRADIENT RADIAL PASS\n", failures);
    return failures != 0;
}

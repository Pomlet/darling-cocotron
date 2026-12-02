// Copyright (C) 2026 Lubos Dolezel
// Pomlet guest test: drawing a part of a bitmap or custom image (as nine-part drawing
// does) gives that part's pixels, keeps giving them when repeated, and follows a recached change.
// Darling makes no new cached representation when a draw repeats (it made a window-backed one, with
// an X window, for every part of every draw).
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int g_failures;
static int g_caches;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static IMP g_cachedInit;
static id countingInit(id self, SEL _cmd, NSSize size, NSWindowDepth depth, BOOL separate, BOOL alpha) {
    g_caches++;
    return ((id (*)(id, SEL, NSSize, NSWindowDepth, BOOL, BOOL))g_cachedInit)(self, _cmd, size, depth, separate, alpha);
}

@interface Halves : NSObject
@property (retain) NSColor *right;
@property int draws;
@end

@implementation Halves
- (void) drawRep: (NSCustomImageRep *) rep {
    [self setDraws: [self draws] + 1];
    [[NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1] setFill];
    NSRectFill(NSMakeRect(0, 0, 10, 10));
    [[self right] setFill];
    NSRectFill(NSMakeRect(10, 0, 10, 10));
}
@end

static void fill(NSBitmapImageRep *rep, NSInteger x0, NSInteger x1, NSColor *color) {
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
        for (NSInteger x = x0; x < x1; x++) [rep setColor: color atX: x y: y];
}

// Draws the source part of image into a 10x10 bitmap and returns the centre pixel.
static NSColor *drawPart(NSImage *image, NSRect source) {
    NSBitmapImageRep *target = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 10 pixelsHigh: 10
        bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
        bytesPerRow: 0 bitsPerPixel: 0] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: target]];
    [image drawInRect: NSMakeRect(0, 0, 10, 10) fromRect: source operation: NSCompositingOperationCopy fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    return [target colorAtX: 5 y: 5];
}

static BOOL near(NSColor *color, CGFloat r, CGFloat g, CGFloat b) {
    NSColor *c = [color colorUsingColorSpaceName: NSDeviceRGBColorSpace];
    return fabs([c redComponent] - r) < 0.05 && fabs([c greenComponent] - g) < 0.05 && fabs([c blueComponent] - b) < 0.05;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Method init = class_getInstanceMethod([NSCachedImageRep class], @selector(initWithSize:depth:separate:alpha:));
        g_cachedInit = method_setImplementation(init, (IMP)countingInit);

        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 20 pixelsHigh: 10
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: 0 bitsPerPixel: 0] autorelease];
        fill(rep, 0, 10, [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1]);
        fill(rep, 10, 20, [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1]);
        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(20, 10)] autorelease];
        [image addRepresentation: rep];
        NSUInteger representations = [[image representations] count];

        NSRect left = NSMakeRect(0, 0, 10, 10), right = NSMakeRect(10, 0, 10, 10);
        CHECK(near(drawPart(image, left), 1, 0, 0));
        CHECK(near(drawPart(image, right), 0, 0, 1));
        int caches = g_caches;
        for (int i = 0; i < 20; i++) {
            CHECK(near(drawPart(image, left), 1, 0, 0));
            CHECK(near(drawPart(image, right), 0, 0, 1));
        }
        CHECK(g_caches == caches);
        CHECK([[image representations] count] == representations);

        fill(rep, 10, 20, [NSColor colorWithDeviceRed: 0 green: 1 blue: 0 alpha: 1]);
        [image recache];
        CHECK(near(drawPart(image, right), 0, 1, 0));
        CHECK(near(drawPart(image, left), 1, 0, 0));

        Halves *halves = [[Halves new] autorelease];
        [halves setRight: [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1]];
        NSCustomImageRep *custom = [[[NSCustomImageRep alloc] initWithDrawSelector: @selector(drawRep:)
                                                                          delegate: halves] autorelease];
        [custom setSize: NSMakeSize(20, 10)];
        NSImage *drawn = [[[NSImage alloc] initWithSize: NSMakeSize(20, 10)] autorelease];
        [drawn addRepresentation: custom];
        CHECK(near(drawPart(drawn, left), 1, 0, 0));
        CHECK(near(drawPart(drawn, right), 0, 0, 1));
        caches = g_caches;
        int draws = [halves draws];
        for (int i = 0; i < 20; i++) {
            CHECK(near(drawPart(drawn, left), 1, 0, 0));
            CHECK(near(drawPart(drawn, right), 0, 0, 1));
        }
        CHECK(g_caches == caches && [halves draws] == draws);

        [halves setRight: [NSColor colorWithDeviceRed: 0 green: 1 blue: 0 alpha: 1]];
        [drawn recache];
        CHECK(near(drawPart(drawn, right), 0, 1, 0));
    }
    if (g_failures == 0)
        printf("PASS\n");
    return g_failures != 0;
}

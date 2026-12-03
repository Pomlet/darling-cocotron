// Copyright (C) 2026 Lubos Dolezel
//
// Pomlet contract: -[CALayer renderInContext:] skips what an opaque sublayer hides over the whole clip,
// the sublayers wholly under it and the superlayer's own background, and draws the same pixels as before.
// A sublayer with a transparent pixel, an opacity below 1 or a clip it does not cover hides nothing.
// An opaque layer nested in a clear one hides as much, but no more than a masking container shows.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <string.h>

@interface CALayer (PomletRendering)
- (id)_contentsForRendering:(CGRect *)rect;
@end

static unsigned rendered;

// Counts how often it is drawn.
@interface CountingLayer : CALayer
@end
@implementation CountingLayer
- (id)_contentsForRendering:(CGRect *)rect {
    rendered++;
    return [super _contentsForRendering:rect];
}
@end

static int failures;

static void report(const char *name, BOOL ok) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

// A 20x20 image of one colour (0xAARRGGBB, premultiplied), with a clear top-left pixel if holed.
static CGImageRef createImage(uint32_t color, BOOL holed) {
    uint32_t pixels[20 * 20];
    for (int i = 0; i < 20 * 20; i++)
        pixels[i] = color;
    if (holed)
        pixels[0] = 0;

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 20, 20, 8, 80, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return image;
}

static CGRect underFrame = {{5, 5}, {20, 20}};
static BOOL underNested;
static CGRect overContainer = {{0, 0}, {0, 0}};

// Renders a red root with a green counting sublayer at underFrame under a blue 20x20 sublayer, clipped
// to clip, and returns the colour (0xRRGGBB) at (x, y) from the bottom left.
static uint32_t render(BOOL holed, float opacity, CGRect clip, int x, int y) {
    CALayer *root = [CALayer layer];
    root.bounds = CGRectMake(0, 0, 40, 40);
    root.anchorPoint = CGPointZero;
    CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
    root.backgroundColor = red;
    CGColorRelease(red);

    CountingLayer *under = [CountingLayer layer];
    under.frame = underFrame;
    // Its own _contentsForRendering: could draw outside its frame; masking keeps it to its frame.
    under.masksToBounds = YES;
    CGImageRef green = createImage(0xFF00FF00, NO);
    under.contents = (id)green;
    CGImageRelease(green);
    if (underNested) {
        // In an unmasked container at underFrame, as a view's layer holds its subviews' layers.
        CALayer *container = [CALayer layer];
        container.frame = underFrame;
        under.frame = CGRectMake(1, 1, 5, 5);
        [container addSublayer:under];
        [root addSublayer:container];
    } else {
        [root addSublayer:under];
    }

    CALayer *over = [CALayer layer];
    over.frame = CGRectMake(10, 10, 20, 20);
    CGImageRef blue = createImage(0xFF0000FF, holed);
    over.contents = (id)blue;
    CGImageRelease(blue);
    over.opacity = opacity;
    if (!CGRectIsEmpty(overContainer)) {
        // A clear container holding it at the same place, masking if smaller.
        CALayer *container = [CALayer layer];
        container.frame = overContainer;
        container.masksToBounds = overContainer.size.width < 20;
        over.frame = CGRectMake(10 - overContainer.origin.x, 10 - overContainer.origin.y, 20, 20);
        [container addSublayer:over];
        [root addSublayer:container];
    } else {
        [root addSublayer:over];
    }

    uint32_t pixels[40 * 40];
    memset(pixels, 0, sizeof(pixels));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 40, 40, 8, 160, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    CGContextClipToRect(context, clip);
    rendered = 0;
    [root renderInContext:context];
    CGContextRelease(context);
    return pixels[(39 - y) * 40 + x] & 0xFFFFFF;
}

int main(void) {
    @autoreleasepool {
        CGRect inside = CGRectMake(12, 12, 10, 10), wider = CGRectMake(0, 0, 40, 40);

        report("an opaque sublayer over the clip shows", render(NO, 1, inside, 15, 15) == 0x0000FF);
        report("it hides the sublayer under it", rendered == 0);
        report("a clip it does not cover draws the rest", render(NO, 1, wider, 6, 6) == 0x00FF00 && rendered == 1);
        report("the uncovered superlayer shows", render(NO, 1, wider, 2, 2) == 0xFF0000);
        render(YES, 1, CGRectMake(10, 10, 20, 20), 15, 15);
        report("a transparent pixel hides nothing", rendered == 1);
        underFrame = CGRectMake(12, 12, 10, 10);
        report("a sublayer wholly under one above it is not drawn", render(NO, 1, wider, 2, 2) == 0xFF0000 && rendered == 0);
        underNested = YES;
        report("nor one nested in an unmasked layer wholly under it", render(NO, 1, wider, 2, 2) == 0xFF0000 && rendered == 0);
        underFrame = CGRectMake(5, 5, 20, 20);
        report("one nested partly outside it is drawn", render(NO, 1, wider, 7, 7) == 0x00FF00 && rendered == 1);
        underNested = NO;
        report("an opacity below 1 hides nothing", render(NO, 0.5, inside, 15, 15) != 0x0000FF && rendered == 1);
        overContainer = CGRectMake(5, 5, 30, 30);
        report("an opaque layer nested in a clear one hides the sublayer under it",
               render(NO, 1, inside, 15, 15) == 0x0000FF && rendered == 0);
        overContainer = CGRectMake(10, 10, 8, 30);
        report("a masking container hides only what it shows",
               render(NO, 1, inside, 20, 15) == 0x00FF00 && rendered == 1);
        overContainer = CGRectZero;

        printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    }
    return failures != 0;
}

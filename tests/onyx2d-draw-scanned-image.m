// Pomlet contract: an image whose clear pixels O2ImageIsOpaque has found is drawn blended only where it is
// not clear, with the same pixels as before, flipped or not, at any alpha and under a clip.
#import <Foundation/Foundation.h>
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <string.h>

typedef void *O2ImageRef;
BOOL O2ImageIsOpaque(O2ImageRef self);
BOOL O2ImageGetScannedContentBounds(O2ImageRef self, size_t bounds[4]);

static int failures;

static void report(const char *name, BOOL ok) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

// A 30x20 image, clear but for a half-transparent green 6x4 block at (9, 5) and an opaque red pixel at (20, 14).
static CGImageRef createImage(void) {
    static uint32_t pixels[30 * 20];
    memset(pixels, 0, sizeof(pixels));
    for (int y = 5; y < 9; y++)
        for (int x = 9; x < 15; x++)
            pixels[y * 30 + x] = 0x80008000;
    pixels[14 * 30 + 20] = 0xFFFF0000;

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 30, 20, 8, 120, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return image;
}

// Draws image over a grey 40x40 surface at (3, 7), flipped if asked, and copies the surface to pixels.
static void draw(CGImageRef image, BOOL flipped, CGFloat alpha, BOOL clipped, uint32_t pixels[40 * 40]) {
    for (int i = 0; i < 40 * 40; i++)
        pixels[i] = 0xFF808080;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 40, 40, 8, 160, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if (clipped)
        CGContextClipToRect(context, CGRectMake(10, 10, 15, 30));
    if (flipped) {
        CGContextTranslateCTM(context, 0, 40);
        CGContextScaleCTM(context, 1, -1);
    }
    CGContextSetAlpha(context, alpha);
    CGContextDrawImage(context, CGRectMake(3, 7, 30, 20), image);
    CGContextRelease(context);
}

int main(void) {
    @autoreleasepool {
        static uint32_t after[40 * 40];
        CGImageRef image = createImage();
        size_t bounds[4];

        report("an unscanned image has no known content", !O2ImageGetScannedContentBounds((O2ImageRef) image, bounds));
        BOOL same = YES;
        static uint32_t expected[4][40 * 40];
        for (int i = 0; i < 4; i++)
            draw(image, i & 1, i & 2 ? 0.5 : 1, i & 2, expected[i]);

        report("it is not opaque", !O2ImageIsOpaque((O2ImageRef) image));
        report("its content is found", O2ImageGetScannedContentBounds((O2ImageRef) image, bounds) &&
                                           bounds[0] == 9 && bounds[1] == 5 && bounds[2] == 21 && bounds[3] == 15);
        for (int i = 0; i < 4; i++) {
            draw(image, i & 1, i & 2 ? 0.5 : 1, i & 2, after);
            same = same && memcmp(after, expected[i], sizeof(after)) == 0;
        }
        report("it draws the same pixels, flipped or not, clipped and at half alpha", same);
        // The red pixel, at (23, 12) from the bottom left unflipped.
        report("its pixels are drawn", expected[0][(39 - 12) * 40 + 23] == 0xFFFF0000);
        CGImageRelease(image);

        printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    }
    return failures != 0;
}

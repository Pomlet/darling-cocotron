// (Pomlet). 8-bit CMYK pixels are C, M, Y, K bytes, with the default
// byte order as with the big-endian one, as Quartz lays out CMYK bitmap
// contexts ("Supported Pixel Formats" lists CMYK with kCGImageAlphaNone only).
// Onyx2D converts them without colour management, as it converts a device CMYK
// colour: r = (1 - c)(1 - k), and so on (QUIRK: macOS matches through a
// profile; the expected values are this approximation's, within 1). Checks:
// - a CMYK CGImage drawn into an RGB context gives white, cyan, magenta,
//   yellow, black and half black, and opaque pixels;
// - the image drawn into a CMYK context keeps its bytes when K is 0;
// - half-transparent blue blended over white on a CMYK surface gives half cyan
//   and half magenta, which needs the surface's pixels read back correctly;
// - the image of a CMYK context reads back as the colour drawn into it.
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define N 6

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static const uint8_t cmykPixels[N * 4] = {
    0, 0, 0, 0,
    255, 0, 0, 0,
    0, 255, 0, 0,
    0, 0, 255, 0,
    0, 0, 0, 255,
    0, 0, 0, 128,
};

static const uint8_t expectedRGB[N * 3] = {
    255, 255, 255,
    0, 255, 255,
    255, 0, 255,
    255, 255, 0,
    0, 0, 0,
    127, 127, 127,
};

static int near(int a, int b)
{
    return abs(a - b) <= 1;
}

static CGImageRef createCMYKImage(void)
{
    CGColorSpaceRef cmyk = CGColorSpaceCreateDeviceCMYK();
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, cmykPixels, sizeof(cmykPixels), NULL);
    CGImageRef image = CGImageCreate(N, 1, 8, 32, N * 4, cmyk, kCGImageAlphaNone, provider, NULL, false,
                                     kCGRenderingIntentDefault);

    CGDataProviderRelease(provider);
    CGColorSpaceRelease(cmyk);
    return image;
}

static CGContextRef createCMYKContext(void *pixels, size_t width, CGBitmapInfo byteOrder)
{
    CGColorSpaceRef cmyk = CGColorSpaceCreateDeviceCMYK();
    CGContextRef context = CGBitmapContextCreate(pixels, width, 1, 8, width * 4, cmyk, kCGImageAlphaNone | byteOrder);

    CGColorSpaceRelease(cmyk);
    return context;
}

static void drawIntoRGB(CGImageRef image, const char *what)
{
    uint8_t rgba[N * 4];
    memset(rgba, 0, sizeof(rgba));

    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(rgba, N, 1, 8, N * 4, rgb,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);
    CHECK(context != NULL, "%s: RGB context not created", what);
    if (context == NULL)
        return;

    CGContextSetInterpolationQuality(context, kCGInterpolationNone);
    CGContextDrawImage(context, CGRectMake(0, 0, N, 1), image);
    CGContextRelease(context);

    for (int i = 0; i < N; i++) {
        const uint8_t *p = rgba + i * 4;
        const uint8_t *e = expectedRGB + i * 3;

        CHECK(near(p[0], e[0]) && near(p[1], e[1]) && near(p[2], e[2]) && p[3] == 255,
              "%s: pixel %d is %u %u %u %u, expected %u %u %u 255", what, i, p[0], p[1], p[2], p[3], e[0], e[1], e[2]);
    }
}

static void checkImageIntoCMYK(CGImageRef image)
{
    uint8_t pixels[4 * 4];
    memset(pixels, 0x55, sizeof(pixels));

    CGContextRef context = createCMYKContext(pixels, 4, kCGBitmapByteOrderDefault);
    CHECK(context != NULL, "CMYK context with the default byte order not created");
    if (context == NULL)
        return;

    CGContextSetInterpolationQuality(context, kCGInterpolationNone);
    CGContextDrawImage(context, CGRectMake(0, 0, N, 1), image);
    CGContextRelease(context);

    for (int i = 0; i < 4; i++) {
        const uint8_t *p = pixels + i * 4;
        const uint8_t *e = cmykPixels + i * 4;

        CHECK(near(p[0], e[0]) && near(p[1], e[1]) && near(p[2], e[2]) && p[3] == 0,
              "CMYK pixel %d is %u %u %u %u, expected %u %u %u 0", i, p[0], p[1], p[2], p[3], e[0], e[1], e[2]);
    }
}

static void checkBlendOnCMYK(CGBitmapInfo byteOrder, const char *what)
{
    uint8_t pixels[4 * 4];

    CGContextRef context = createCMYKContext(pixels, 4, byteOrder);
    CHECK(context != NULL, "%s: CMYK context not created", what);
    if (context == NULL)
        return;

    CGContextSetRGBFillColor(context, 1, 1, 1, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 4, 1));
    CGContextSetRGBFillColor(context, 0, 0, 1, 0.5);
    CGContextFillRect(context, CGRectMake(0, 0, 4, 1));

    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);

    for (int i = 0; i < 4; i++) {
        const uint8_t *p = pixels + i * 4;

        CHECK(abs(p[0] - 128) <= 2 && abs(p[1] - 128) <= 2 && p[2] <= 1 && p[3] == 0,
              "%s: blended pixel %d is %u %u %u %u, expected 128 128 0 0", what, i, p[0], p[1], p[2], p[3]);
    }

    CHECK(image != NULL, "%s: no image of the CMYK context", what);
    if (image == NULL)
        return;

    uint8_t rgba[4];
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef rgbContext = CGBitmapContextCreate(rgba, 1, 1, 8, 4, rgb,
                                                    kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);
    CGContextDrawImage(rgbContext, CGRectMake(0, 0, 4, 1), image);
    CGContextRelease(rgbContext);
    CGImageRelease(image);

    CHECK(abs(rgba[0] - 127) <= 2 && abs(rgba[1] - 127) <= 2 && rgba[2] >= 254 && rgba[3] == 255,
          "%s: context image reads %u %u %u %u, expected 127 127 255 255", what, rgba[0], rgba[1], rgba[2], rgba[3]);
}

int main(void)
{
    CGImageRef image = createCMYKImage();
    CHECK(image != NULL, "CMYK image not created");
    if (image != NULL) {
        drawIntoRGB(image, "CMYK image");
        checkImageIntoCMYK(image);
        CGImageRelease(image);
    }

    checkBlendOnCMYK(kCGBitmapByteOrderDefault, "default byte order");
    checkBlendOnCMYK(kCGBitmapByteOrder32Big, "32-bit big-endian");

    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}

// (Pomlet). CGImages with 16-bit RGB samples draw with the 8 most
// significant bits of each sample, rounded. Checks, drawing 1x2 images into an
// 8-bit RGBA context:
// - 48-bit pixels with no alpha, big- and little-endian, are opaque;
// - 64-bit pixels with premultiplied last alpha keep their colour and alpha;
// - 64-bit pixels with straight first alpha are premultiplied;
// - the default byte order of 16-bit samples is the host's.
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static void put(uint8_t *bytes, uint16_t value, int big)
{
    bytes[0] = big ? value >> 8 : value & 0xFF;
    bytes[1] = big ? value & 0xFF : value >> 8;
}

// Draws two pixels of the given 16-bit samples into premultiplied RGBA bytes.
static int draw(const uint16_t *samples, int perPixel, CGBitmapInfo info, int big, uint8_t out[8])
{
    uint8_t bytes[2 * 4 * 2];
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef provider;
    CGImageRef image;
    CGContextRef context;
    int i;

    for (i = 0; i < 2 * perPixel; i++)
        put(bytes + 2 * i, samples[i], big);
    provider = CGDataProviderCreateWithData(NULL, bytes, 2 * perPixel * 2, NULL);
    image = CGImageCreate(2, 1, 16, 16 * perPixel, 2 * perPixel * 2, rgb, info, provider, NULL, false,
                          kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    memset(out, 0, 8);
    context = CGBitmapContextCreate(out, 2, 1, 8, 8, rgb, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);
    if (image == NULL || context == NULL) {
        CGImageRelease(image);
        CGContextRelease(context);
        return 0;
    }
    CGContextSetBlendMode(context, kCGBlendModeCopy);
    CGContextDrawImage(context, CGRectMake(0, 0, 2, 1), image);
    CGContextRelease(context);
    CGImageRelease(image);
    return 1;
}

static int near(int a, int b)
{
    return abs(a - b) <= 1;
}

static void expect(int line, const char *what, const uint8_t got[8], const uint8_t want[8])
{
    int i;

    for (i = 0; i < 8; i++)
        if (!near(got[i], want[i])) {
            failures++;
            printf("FAIL line %d: %s: byte %d is %d, want %d\n", line, what, i, got[i], want[i]);
            return;
        }
}

int main(void)
{
    static const uint16_t opaque[] = {0xFFFF, 0x8000, 0x0000, 0x0000, 0x4000, 0xFFFF};
    static const uint8_t opaqueWant[] = {255, 128, 0, 255, 0, 64, 255, 255};
    static const uint16_t premultipliedLast[] = {0x8000, 0x0000, 0x0000, 0x8000, 0x0000, 0x0000, 0x0000, 0x0000};
    static const uint8_t premultipliedLastWant[] = {128, 0, 0, 128, 0, 0, 0, 0};
    static const uint16_t straightFirst[] = {0x8000, 0xFFFF, 0x0000, 0xFFFF, 0xFFFF, 0x0000, 0xFFFF, 0x0000};
    static const uint8_t straightFirstWant[] = {128, 0, 128, 128, 0, 255, 0, 255};
    uint8_t out[8];
    int big;
    int host;

    for (big = 0; big <= 1; big++) {
        CGBitmapInfo order = big ? kCGBitmapByteOrder16Big : kCGBitmapByteOrder16Little;
        const char *name = big ? "big-endian" : "little-endian";

        CHECK(draw(opaque, 3, kCGImageAlphaNone | order, big, out), "%s 48-bit image is created", name);
        expect(__LINE__, name, out, opaqueWant);
        CHECK(draw(premultipliedLast, 4, kCGImageAlphaPremultipliedLast | order, big, out),
              "%s 64-bit premultiplied image is created", name);
        expect(__LINE__, name, out, premultipliedLastWant);
        CHECK(draw(straightFirst, 4, kCGImageAlphaFirst | order, big, out), "%s 64-bit straight image is created",
              name);
        expect(__LINE__, name, out, straightFirstWant);
    }

    host = *(uint8_t *) &(uint16_t) {1} == 0;
    CHECK(draw(premultipliedLast, 4, kCGImageAlphaPremultipliedLast, host, out), "default-order image is created");
    expect(__LINE__, "default order", out, premultipliedLastWant);

    if (failures) {
        printf("%d failure(s)\n", failures);
        return 1;
    }
    puts("PASS: 16-bit RGB images read in either byte order, the default being the host's");
    return 0;
}

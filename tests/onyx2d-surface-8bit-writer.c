// (Pomlet). Fills go through the surface's 8-bit writer whatever the
// format. A CMYK bitmap context (8-bit components, big-endian words) had only a
// float writer, so filling it called a NULL function pointer. An opaque fill
// now lands as C = 1 - R, M = 1 - G, Y = 1 - B and K = 0, as the float writer
// stores it (QUIRK: no colour management, no black generation). A context in a
// format Onyx2D can read but not write (straight alpha first) drops the drawing
// instead of crashing; macOS refuses to create one, so NULL passes too.
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define W 4
#define H 3

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static void checkCMYK(void)
{
    uint8_t pixels[W * H * 4];
    memset(pixels, 0x55, sizeof(pixels));

    CGColorSpaceRef cmyk = CGColorSpaceCreateDeviceCMYK();
    CGContextRef context = CGBitmapContextCreate(pixels, W, H, 8, W * 4, cmyk,
        kCGImageAlphaNone | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cmyk);
    CHECK(context != NULL, "CMYK context not created");
    if (context == NULL)
        return;

    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, W, H));
    CGContextRelease(context);

    for (int i = 0; i < W * H; i++) {
        const uint8_t *p = pixels + i * 4;

        CHECK(p[0] == 0 && p[1] == 255 && p[2] == 255 && p[3] == 0,
              "pixel %d is %u %u %u %u, expected 0 255 255 0", i, p[0], p[1], p[2], p[3]);
    }
}

static void checkUnwritableFormat(void)
{
    uint8_t pixels[W * H * 4];
    memset(pixels, 0x55, sizeof(pixels));

    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, W, H, 8, W * 4, rgb,
        kCGImageAlphaFirst | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);
    if (context == NULL)
        return;

    CGContextSetRGBFillColor(context, 0, 0, 1, 1);
    CGContextFillRect(context, CGRectMake(0, 0, W, H));
    CGContextSetRGBFillColor(context, 0, 1, 0, 0.5);
    CGContextFillRect(context, CGRectMake(0.5, 0.5, 2, 1));
    CGContextRelease(context);
}

int main(void)
{
    checkCMYK();
    checkUnwritableFormat();
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}

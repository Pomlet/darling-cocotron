// Images drawn at their own size on whole-pixel positions inside a clip change only the clipped pixels: inside it
// they give source-over (or the source, when copying), outside it the surface keeps its pixels, and on the clip's
// antialiased edge each channel lies between the two.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 24, H = 8 };

static int failures;

static unsigned next(unsigned *seed) {
    *seed = *seed * 1103515245u + 12345u;
    return *seed >> 16;
}

static int over(int s, int d, int a) {
    return s + (d * (255 - a) + 127) / 255;
}

static void run(int bgra, int copy) {
    unsigned seed = 11 + bgra * 3 + copy;
    unsigned char *source = calloc(W * H, 4);
    for (int i = 0; i < W * H; i++) {
        unsigned a = i % 5 == 0 ? 255 : next(&seed) % 256;
        unsigned char p[4];
        for (int c = 0; c < 3; c++)
            p[c] = next(&seed) % (a + 1);
        p[3] = a;
        unsigned char *to = source + i * 4;
        if (bgra) {
            to[0] = p[2]; to[1] = p[1]; to[2] = p[0]; to[3] = p[3];
        } else
            memcpy(to, p, 4);
    }

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo sourceInfo = bgra ? kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little
                                   : kCGImageAlphaPremultipliedLast;
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, source, W * H * 4, NULL);
    CGImageRef image = CGImageCreate(W, H, 8, 32, W * 4, space, sourceInfo, provider, NULL, false,
                                     kCGRenderingIntentDefault);

    unsigned char *surface = calloc(W * H, 4), *under = calloc(W * H, 4);
    for (int i = 0; i < W * H; i++) {
        unsigned a = next(&seed) % 2 ? 255 : next(&seed) % 256;
        for (int c = 0; c < 3; c++)
            under[i * 4 + c] = next(&seed) % (a + 1);
        under[i * 4 + 3] = a;
    }
    memcpy(surface, under, W * H * 4);
    CGContextRef context = CGBitmapContextCreate(surface, W, H, 8, W * 4, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    // Columns 4 to 14 and rows 2 to 5 from the top; column 3 is half covered.
    CGContextClipToRect(context, CGRectMake(3.5, H - 6, 11.5, 4));
    if (copy)
        CGContextSetBlendMode(context, kCGBlendModeCopy);
    CGContextDrawImage(context, CGRectMake(0, 0, W, H), image);

    int wrong = 0;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            const unsigned char *d = under + (y * W + x) * 4, *got = surface + (y * W + x) * 4;
            const unsigned char *s = source + (y * W + x) * 4;
            // The surface is B, G, R, A in memory.
            int sc[4] = {bgra ? s[0] : s[2], s[1], bgra ? s[2] : s[0], s[3]};
            int inside = y >= 2 && y < 6 && x >= 4 && x < 15, edge = y >= 2 && y < 6 && x == 3;
            for (int c = 0; c < 4; c++) {
                int full = copy ? sc[c] : over(sc[c], d[c], sc[3]);
                int lo = inside ? full : edge ? (full < d[c] ? full : d[c]) : d[c];
                int hi = inside ? full : edge ? (full > d[c] ? full : d[c]) : d[c];
                if ((got[c] < lo - 1 || got[c] > hi + 1) && wrong++ < 3)
                    fprintf(stderr, "FAIL %s%s at %d,%d channel %d: %d, want %d..%d\n", bgra ? "BGRA" : "RGBA",
                            copy ? " copy" : "", x, y, c, got[c], lo, hi);
            }
        }
    failures += wrong != 0;

    CGContextRelease(context);
    CGImageRelease(image);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
    free(surface);
    free(under);
    free(source);
}

int main(void) {
    for (int bgra = 0; bgra < 2; bgra++)
        for (int copy = 0; copy < 2; copy++)
            run(bgra, copy);
    if (failures) {
        fprintf(stderr, "onyx2d-image-pixel-clip: %d failures\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}

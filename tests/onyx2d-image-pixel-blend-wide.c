// Images with partial alpha drawn at their own size on whole-pixel positions, wider than one
// block of the row blend and of every length remainder, give premultiplied source-over pixel for pixel, in both
// pixel orders. Runs of clear and opaque pixels are mixed in, as in window layers.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { H = 3, SURFACE_W = 48, SURFACE_H = 6, LEFT = 3, TOP = 2 };

static int failures;

static unsigned next(unsigned *seed) {
    *seed = *seed * 1103515245u + 12345u;
    return *seed >> 16;
}

// A premultiplied pixel as R, G, B, A: clear and opaque runs, then random alpha.
static void sourcePixel(unsigned *seed, int x, unsigned char out[4]) {
    unsigned a = x % 11 < 4 ? 0 : x % 11 < 7 ? 255 : next(seed) % 256;
    for (int c = 0; c < 3; c++)
        out[c] = a ? next(seed) % (a + 1) : 0;
    out[3] = a;
}

static int over(int s, int d, int a) {
    return s + (d * (255 - a) + 127) / 255;
}

static void run(int width, int bgra) {
    unsigned seed = 7 + width * 31 + bgra;
    unsigned char *source = calloc(width * H, 4);
    for (int y = 0; y < H; y++)
        for (int x = 0; x < width; x++) {
            unsigned char p[4];
            sourcePixel(&seed, x, p);
            unsigned char *to = source + (y * width + x) * 4;
            if (bgra) {
                to[0] = p[2]; to[1] = p[1]; to[2] = p[0]; to[3] = p[3];
            } else
                memcpy(to, p, 4);
        }

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo sourceInfo = bgra ? kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little
                                   : kCGImageAlphaPremultipliedLast;
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, source, width * H * 4, NULL);
    CGImageRef image = CGImageCreate(width, H, 8, 32, width * 4, space, sourceInfo, provider, NULL, false,
                                     kCGRenderingIntentDefault);

    unsigned char *surface = calloc(SURFACE_W * SURFACE_H, 4);
    unsigned char *under = calloc(SURFACE_W * SURFACE_H, 4);
    for (int i = 0; i < SURFACE_W * SURFACE_H; i++) {
        unsigned a = next(&seed) % 2 ? 255 : next(&seed) % 256;
        for (int c = 0; c < 3; c++)
            under[i * 4 + c] = next(&seed) % (a + 1);
        under[i * 4 + 3] = a;
    }
    memcpy(surface, under, SURFACE_W * SURFACE_H * 4);
    CGContextRef context = CGBitmapContextCreate(surface, SURFACE_W, SURFACE_H, 8, SURFACE_W * 4, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    // TOP rows from the top of the surface; the context's origin is at the bottom.
    CGContextDrawImage(context, CGRectMake(LEFT, SURFACE_H - TOP - H, width, H), image);

    int wrong = 0;
    for (int y = 0; y < SURFACE_H; y++)
        for (int x = 0; x < SURFACE_W; x++) {
            const unsigned char *d = under + (y * SURFACE_W + x) * 4, *got = surface + (y * SURFACE_W + x) * 4;
            unsigned char want[4];
            memcpy(want, d, 4);
            int sx = x - LEFT, sy = y - TOP;
            if (sx >= 0 && sx < width && sy >= 0 && sy < H) {
                const unsigned char *s = source + (sy * width + sx) * 4;
                // The surface is B, G, R, A in memory.
                int r = bgra ? s[2] : s[0], g = s[1], b = bgra ? s[0] : s[2], a = s[3];
                want[0] = over(b, d[0], a);
                want[1] = over(g, d[1], a);
                want[2] = over(r, d[2], a);
                want[3] = over(a, d[3], a);
            }
            for (int c = 0; c < 4; c++)
                if (abs(got[c] - want[c]) > 1 && wrong++ < 3)
                    fprintf(stderr, "FAIL width %d %s at %d,%d channel %d: %d, want %d\n", width,
                            bgra ? "BGRA" : "RGBA", x, y, c, got[c], want[c]);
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
    for (int width = 1; width <= 40; width += width < 9 ? 1 : 13)
        for (int bgra = 0; bgra < 2; bgra++)
            run(width, bgra);
    if (failures) {
        fprintf(stderr, "onyx2d-image-pixel-blend-wide: %d failures\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}

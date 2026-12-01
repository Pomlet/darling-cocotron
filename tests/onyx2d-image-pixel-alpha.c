// Images drawn at their own size on whole-pixel positions under a context alpha, as faded layers are, blend each
// premultiplied pixel scaled by that alpha over the surface: in both pixel orders, with and without an alpha channel,
// and not at all at alpha 0.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 13, H = 3, SURFACE_W = 20, SURFACE_H = 6, LEFT = 4, TOP = 2 };

static int failures;

static unsigned next(unsigned *seed) {
    *seed = *seed * 1103515245u + 12345u;
    return *seed >> 16;
}

static int scaled(int v, int alpha) {
    return (v * alpha + 127) / 255;
}

static int over(int s, int d, int a) {
    return s + (d * (255 - a) + 127) / 255;
}

// kind 0: premultiplied R, G, B, A; 1: premultiplied B, G, R, A (little-endian ARGB); 2: opaque, alpha skipped.
static void run(int kind, double alpha) {
    unsigned seed = 3 + kind * 17 + (unsigned) (alpha * 100);
    unsigned char source[W * H * 4], color[W * H * 4];
    for (int i = 0; i < W * H; i++) {
        unsigned a = kind == 2 ? 255 : i % 5 == 0 ? 0 : i % 5 == 1 ? 255 : next(&seed) % 256;
        for (int c = 0; c < 3; c++)
            color[i * 4 + c] = next(&seed) % (a + 1);
        color[i * 4 + 3] = a;
        unsigned char *to = source + i * 4;
        if (kind == 1) {
            to[0] = color[i * 4 + 2]; to[1] = color[i * 4 + 1]; to[2] = color[i * 4]; to[3] = a;
        } else {
            memcpy(to, color + i * 4, 3);
            to[3] = kind == 2 ? next(&seed) % 256 : a;
        }
    }

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo info = kind == 1 ? kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little
                      : kind == 2 ? kCGImageAlphaNoneSkipLast
                                  : kCGImageAlphaPremultipliedLast;
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, source, sizeof source, NULL);
    CGImageRef image = CGImageCreate(W, H, 8, 32, W * 4, space, info, provider, NULL, false,
                                     kCGRenderingIntentDefault);

    unsigned char surface[SURFACE_W * SURFACE_H * 4], under[SURFACE_W * SURFACE_H * 4];
    for (int i = 0; i < SURFACE_W * SURFACE_H; i++) {
        unsigned a = next(&seed) % 2 ? 255 : next(&seed) % 256;
        for (int c = 0; c < 3; c++)
            under[i * 4 + c] = next(&seed) % (a + 1);
        under[i * 4 + 3] = a;
    }
    memcpy(surface, under, sizeof surface);
    CGContextRef context = CGBitmapContextCreate(surface, SURFACE_W, SURFACE_H, 8, SURFACE_W * 4, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGContextSetAlpha(context, alpha);
    // TOP rows from the top of the surface; the context's origin is at the bottom.
    CGContextDrawImage(context, CGRectMake(LEFT, SURFACE_H - TOP - H, W, H), image);

    int a8 = (int) (alpha * 255 + 0.5), wrong = 0;
    for (int y = 0; y < SURFACE_H; y++)
        for (int x = 0; x < SURFACE_W; x++) {
            const unsigned char *d = under + (y * SURFACE_W + x) * 4, *got = surface + (y * SURFACE_W + x) * 4;
            unsigned char want[4];
            memcpy(want, d, 4);
            int sx = x - LEFT, sy = y - TOP;
            if (sx >= 0 && sx < W && sy >= 0 && sy < H) {
                const unsigned char *s = color + (sy * W + sx) * 4;
                int a = scaled(s[3], a8);
                // The surface is B, G, R, A in memory.
                want[0] = over(scaled(s[2], a8), d[0], a);
                want[1] = over(scaled(s[1], a8), d[1], a);
                want[2] = over(scaled(s[0], a8), d[2], a);
                want[3] = over(a, d[3], a);
            }
            for (int c = 0; c < 4; c++)
                if (abs(got[c] - want[c]) > 1 && wrong++ < 3)
                    fprintf(stderr, "FAIL kind %d alpha %g at %d,%d channel %d: %d, want %d\n", kind, alpha, x, y, c,
                            got[c], want[c]);
        }
    failures += wrong != 0;

    CGContextRelease(context);
    CGImageRelease(image);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
}

int main(void) {
    const double alphas[] = {0, 0.25, 0.5, 0.9, 1};
    for (int kind = 0; kind < 3; kind++)
        for (int i = 0; i < 5; i++)
            run(kind, alphas[i]);
    if (failures) {
        fprintf(stderr, "onyx2d-image-pixel-alpha: %d failures\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}

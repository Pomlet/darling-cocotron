// Solid rectangles whose edges fall on pixel boundaries fill exactly their pixels: an opaque color replaces them,
// a translucent one is blended source over, copying and clearing replace them, and a clip limits all of them,
// blending its antialiased edge between the old pixel and the filled one. Pixels outside stay as they were.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 20, H = 10 };

static int failures;

static unsigned next(unsigned *seed) {
    *seed = *seed * 1103515245u + 12345u;
    return *seed >> 16;
}

static int over(int s, int d, int a) {
    return s + (d * (255 - a) + 127) / 255;
}

enum { OPAQUE, TRANSLUCENT, COPY, CLEAR, CASES };
static const char *names[] = {"opaque", "translucent", "copy", "clear"};

// Fills columns 2 to 13 and rows 3 to 7 from the top, under a clip that leaves columns 5 to 16, with column 4
// half covered, or no clip.
static void run(int kind, int clipped, int scaled) {
    unsigned seed = 5 + kind * 7 + clipped;
    unsigned char *surface = calloc(W * H, 4), *under = calloc(W * H, 4);
    for (int i = 0; i < W * H; i++) {
        unsigned a = next(&seed) % 2 ? 255 : next(&seed) % 256;
        for (int c = 0; c < 3; c++)
            under[i * 4 + c] = next(&seed) % (a + 1);
        under[i * 4 + 3] = a;
    }
    memcpy(surface, under, W * H * 4);

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(surface, W, H, 8, W * 4, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    if (clipped)
        CGContextClipToRect(context, CGRectMake(4.5, 0, 12.5, H));
    // A scaled user space whose rectangle still lands on whole pixels.
    if (scaled)
        CGContextScaleCTM(context, 2, 0.5);
    CGRect rect = CGRectMake(2, H - 8, 12, 5);
    if (scaled)
        rect = CGRectMake(1, (H - 8) * 2, 6, 10);

    // Color 0.2, 0.4, 0.6 (B, G, R in memory: 153, 102, 51), alpha 1 or 0.5 premultiplied.
    int color[4] = {153, 102, 51, 255};
    if (kind == TRANSLUCENT) {
        CGContextSetRGBFillColor(context, 0.2, 0.4, 0.6, 0.5);
        color[0] = 77; color[1] = 51; color[2] = 26; color[3] = 128;
    } else
        CGContextSetRGBFillColor(context, 0.2, 0.4, 0.6, 1);
    if (kind == COPY) {
        CGContextSetBlendMode(context, kCGBlendModeCopy);
        CGContextSetRGBFillColor(context, 0.2, 0.4, 0.6, 0.5);
        color[0] = 77; color[1] = 51; color[2] = 26; color[3] = 128;
    }
    if (kind == CLEAR) {
        CGContextClearRect(context, rect);
        memset(color, 0, sizeof(color));
    } else
        CGContextFillRect(context, rect);

    int wrong = 0;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            const unsigned char *d = under + (y * W + x) * 4, *got = surface + (y * W + x) * 4;
            int filled = x >= 2 && x < 14 && y >= 3 && y < 8;
            int inside = filled && (!clipped || x >= 5), edge = filled && clipped && x == 4;
            for (int c = 0; c < 4; c++) {
                int full = kind == TRANSLUCENT ? over(color[c], d[c], color[3]) : color[c];
                int lo = inside ? full : edge ? (full < d[c] ? full : d[c]) : d[c];
                int hi = inside ? full : edge ? (full > d[c] ? full : d[c]) : d[c];
                if ((got[c] < lo - 1 || got[c] > hi + 1) && wrong++ < 3)
                    fprintf(stderr, "FAIL %s%s%s at %d,%d channel %d: %d, want %d..%d\n", names[kind],
                            clipped ? " clipped" : "", scaled ? " scaled" : "", x, y, c, got[c], lo, hi);
            }
        }
    failures += wrong != 0;

    CGContextRelease(context);
    CGColorSpaceRelease(space);
    free(surface);
    free(under);
}

int main(void) {
    for (int kind = 0; kind < CASES; kind++)
        for (int clipped = 0; clipped < 2; clipped++)
            for (int scaled = 0; scaled < 2; scaled++)
                run(kind, clipped, scaled);
    if (failures) {
        fprintf(stderr, "onyx2d-fill-rect-pixels: %d failures\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}

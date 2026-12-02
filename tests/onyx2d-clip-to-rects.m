/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Pomlet contract: a clip path keeps its orientation, and clipping to several rectangles keeps exactly the pixels the rectangles cover
// under the nonzero rule (their union, minus where opposite windings cancel) or the even-odd rule, also
// under a scaling CTM and nested in another clip, also when they cover their bounds, and it costs less than rasterizing the same area as a
// general path. A view redrawing more than one rectangle clips to them at every level of the view tree.
// Prints BENCH lines (informational), then PASS or FAIL.
#import <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <sys/time.h>

enum { size = 100 };

static int failures;

static double now(void) { struct timeval tv; gettimeofday(&tv, NULL); return tv.tv_sec * 1e6 + tv.tv_usec; }

static CGContextRef makeContext(void)
{
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, size, size, 8, size * 4, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(context, 0, 0, 0, 1);
    return context;
}

// The alpha of the pixel whose lower left corner is (x, y) in the context's default user space.
static int alphaAt(CGContextRef context, int x, int y)
{
    uint8_t *data = CGBitmapContextGetData(context);
    return data[(size - 1 - y) * CGBitmapContextGetBytesPerRow(context) + x * 4 + 3];
}

static BOOL inside(CGRect rect, int x, int y)
{
    return x >= CGRectGetMinX(rect) && x < CGRectGetMaxX(rect) && y >= CGRectGetMinY(rect) && y < CGRectGetMaxY(rect);
}

// Fills the whole context and compares every pixel with expect(x, y) (in default user space).
static void checkClip(const char *name, CGContextRef context, BOOL (^expect)(int x, int y))
{
    CGContextFillRect(context, CGRectMake(-1000, -1000, 3000, 3000));
    int wrong = 0, firstX = -1, firstY = -1;
    for (int y = 0; y < size; y++)
        for (int x = 0; x < size; x++)
            if (alphaAt(context, x, y) != (expect(x, y) ? 255 : 0)) {
                if (wrong++ == 0)
                    firstX = x, firstY = y;
            }
    if (wrong) {
        failures++;
        printf("FAIL: %s: %d pixels differ, first at (%d, %d), alpha %d\n", name, wrong, firstX, firstY,
               alphaAt(context, firstX, firstY));
    }
}

static void addReversedRect(CGContextRef context, CGRect r)
{
    CGContextMoveToPoint(context, CGRectGetMinX(r), CGRectGetMinY(r));
    CGContextAddLineToPoint(context, CGRectGetMinX(r), CGRectGetMaxY(r));
    CGContextAddLineToPoint(context, CGRectGetMaxX(r), CGRectGetMaxY(r));
    CGContextAddLineToPoint(context, CGRectGetMaxX(r), CGRectGetMinY(r));
    CGContextClosePath(context);
}

// Clips to two rectangles split at x = 50 + split, a new path each time (a clip realized once is reused).
// Clips to two rectangles, or to the same area with a slanted edge that must be rasterized.
static double microsPerClip(BOOL slanted)
{
    CGContextRef context = makeContext();
    int n = 300;
    double t = now();
    for (int i = 0; i < n; i++) {
        CGContextSaveGState(context);
        CGContextMoveToPoint(context, 0, i % 7);
        CGContextAddLineToPoint(context, 50, i % 7);
        CGContextAddLineToPoint(context, slanted ? 50.5 : 50, i % 7 + 90);
        CGContextAddLineToPoint(context, 0, i % 7 + 90);
        CGContextClosePath(context);
        CGContextAddRect(context, CGRectMake(50.5, i % 7, 49.5, 90));
        CGContextClip(context);
        CGContextFillRect(context, CGRectMake(0, 0, 1, 1));
        CGContextRestoreGState(context);
    }
    double micros = (now() - t) / n;
    CGContextRelease(context);
    return micros;
}

int main(void)
{
    @autoreleasepool {
        CGRect a = CGRectMake(10, 10, 30, 20), b = CGRectMake(60, 50, 25, 40), c = CGRectMake(30, 20, 30, 20);

        CGContextRef context = makeContext();
        CGRect disjoint[] = {a, b};
        CGContextClipToRects(context, disjoint, 2);
        checkClip("two rectangles", context, ^BOOL(int x, int y) { return inside(a, x, y) || inside(b, x, y); });
        CGContextRelease(context);

        context = makeContext();
        CGRect overlapping[] = {a, c};
        CGContextClipToRects(context, overlapping, 2);
        checkClip("overlapping rectangles", context, ^BOOL(int x, int y) { return inside(a, x, y) || inside(c, x, y); });
        CGContextRelease(context);

        context = makeContext();
        CGContextAddRect(context, a);
        CGContextAddRect(context, c);
        CGContextEOClip(context);
        checkClip("even-odd rectangles", context, ^BOOL(int x, int y) { return inside(a, x, y) != inside(c, x, y); });
        CGContextRelease(context);

        context = makeContext();
        CGContextAddRect(context, a);
        addReversedRect(context, c);
        CGContextClip(context);
        checkClip("opposite windings", context, ^BOOL(int x, int y) { return inside(a, x, y) != inside(c, x, y); });
        CGContextRelease(context);

        context = makeContext();
        CGContextScaleCTM(context, 2, 2);
        CGRect halves[] = {CGRectMake(5, 5, 15, 10), CGRectMake(30, 25, 12.5, 20)};
        CGContextClipToRects(context, halves, 2);
        checkClip("under a 2x CTM", context, ^BOOL(int x, int y) { return inside(a, x, y) || inside(b, x, y); });
        CGContextRelease(context);

        context = makeContext();
        CGContextClipToRects(context, overlapping, 2);
        CGRect cutA = CGRectMake(0, 15, 100, 10), cutB = CGRectMake(0, 35, 100, 3);
        CGRect cuts[] = {cutA, cutB};
        CGContextClipToRects(context, cuts, 2);
        checkClip("nested in another clip", context, ^BOOL(int x, int y) {
            return (inside(a, x, y) || inside(c, x, y)) && (inside(cutA, x, y) || inside(cutB, x, y));
        });
        CGContextRelease(context);

        // Rectangles that cover their whole bounds clip only to them.
        context = makeContext();
        CGRect repeated[] = {a, a, a};
        CGContextClipToRects(context, repeated, 3);
        checkClip("one rectangle repeated", context, ^BOOL(int x, int y) { return inside(a, x, y); });
        CGContextRelease(context);

        context = makeContext();
        CGContextAddRect(context, a);
        CGContextAddRect(context, a);
        CGContextEOClip(context);
        checkClip("one rectangle twice, even-odd", context, ^BOOL(int x, int y) { return NO; });
        CGContextRelease(context);

        context = makeContext();
        CGContextAddRect(context, a);
        addReversedRect(context, a);
        CGContextClip(context);
        checkClip("one rectangle cancelled by its reverse", context, ^BOOL(int x, int y) { return NO; });
        CGContextRelease(context);

        context = makeContext();
        CGRect tiles[] = {CGRectMake(10, 10, 12, 20), CGRectMake(22, 10, 18, 7), CGRectMake(22, 17, 18, 13)};
        CGContextClipToRects(context, tiles, 3);
        checkClip("tiles of one rectangle", context, ^BOOL(int x, int y) { return inside(a, x, y); });
        CGContextRelease(context);

        // Covering rectangles keep an earlier path clip as it is.
        CGContextRef alone = makeContext(), covered = makeContext();
        CGRect covering[] = {CGRectMake(0, 0, 100, 100), CGRectMake(0, 0, 100, 100)};
        for (int i = 0; i < 2; i++) {
            context = i == 0 ? alone : covered;
            CGContextMoveToPoint(context, 0, 0);
            CGContextAddLineToPoint(context, 100, 0);
            CGContextAddLineToPoint(context, 0, 100);
            CGContextClosePath(context);
            CGContextClip(context);
            if (i == 1)
                CGContextClipToRects(context, covering, 2);
            CGContextFillRect(context, CGRectMake(0, 0, size, size));
        }
        int differ = 0;
        for (int y = 0; y < size; y++)
            for (int x = 0; x < size; x++)
                differ += alphaAt(alone, x, y) != alphaAt(covered, x, y);
        if (differ) {
            failures++;
            printf("FAIL: covering rectangles change %d pixels of a path clip\n", differ);
        }
        CGContextRelease(alone);
        CGContextRelease(covered);

        // Half-pixel edges keep their partial coverage.
        context = makeContext();
        CGRect fractional[] = {CGRectMake(10.5, 10, 20, 20), CGRectMake(60, 60, 20, 20)};
        CGContextClipToRects(context, fractional, 2);
        CGContextFillRect(context, CGRectMake(0, 0, size, size));
        int edge = alphaAt(context, 10, 15), within = alphaAt(context, 20, 15);
        if (!(edge > 64 && edge < 192 && within == 255)) {
            failures++;
            printf("FAIL: a half-pixel clip edge has alpha %d (inside %d)\n", edge, within);
        }
        CGContextRelease(context);

        // A rasterized clip keeps its orientation: the triangle below the diagonal x + y = 100.
        context = makeContext();
        CGContextMoveToPoint(context, 0, 0);
        CGContextAddLineToPoint(context, 100, 0);
        CGContextAddLineToPoint(context, 0, 100);
        CGContextClosePath(context);
        CGContextClip(context);
        CGContextFillRect(context, CGRectMake(0, 0, size, size));
        if (!(alphaAt(context, 80, 10) == 255 && alphaAt(context, 10, 80) == 255 && alphaAt(context, 40, 70) == 0)) {
            failures++;
            printf("FAIL: the triangle clip is upside down: alpha %d at (80, 10), %d at (40, 70)\n",
                   alphaAt(context, 80, 10), alphaAt(context, 40, 70));
        }
        CGContextRelease(context);

        double fast = microsPerClip(NO), rasterized = microsPerClip(YES);
        printf("BENCH clip to 2 rectangles %.0f us, slanted %.0f us\n", fast, rasterized);
        if (!(fast < rasterized)) {
            failures++;
            printf("FAIL: a rectangle clip is not cheaper than a rasterized one\n");
        }

        printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
        return failures != 0;
    }
}

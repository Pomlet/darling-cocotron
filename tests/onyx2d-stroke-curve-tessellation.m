/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Pomlet contract: a stroked curve covers the pixels its ideal outline covers, whatever the
// CTM scale, and stroking a small circle costs about as much as a few straight strokes. The built-in
// context cut every curve into 256 chords and stroked each as a box, so a 20 point spinner ring took
// over 2 ms, about 230 times a rectangle's stroke.
// Prints BENCH lines (informational), then PASS or FAIL.
#import <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <sys/time.h>

enum { size = 200 };

static int failures;

static double now(void) { struct timeval tv; gettimeofday(&tv, NULL); return tv.tv_sec * 1e6 + tv.tv_usec; }

static CGContextRef makeContext(void)
{
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, size, size, 8, size * 4, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetRGBStrokeColor(context, 0, 0, 0, 1);
    return context;
}

static double alphaAt(CGContextRef context, int x, int y)
{
    uint8_t *data = CGBitmapContextGetData(context);
    return data[(size - 1 - y) * CGBitmapContextGetBytesPerRow(context) + x * 4 + 3] / 255.0;
}

// Pixel coverage of the ring of radius r and width w around (cx, cy), limited to angles in [from, to]
// (counterclockwise, radians) when from < to, by 8x8 supersampling.
static double ringCoverage(int x, int y, double cx, double cy, double r, double w, double from, double to)
{
    int inside = 0;
    for (int i = 0; i < 8; i++)
        for (int j = 0; j < 8; j++) {
            double px = x + (i + 0.5) / 8 - cx, py = y + (j + 0.5) / 8 - cy;
            if (fabs(hypot(px, py) - r) > w / 2)
                continue;
            if (from < to) {
                double angle = atan2(py, px);
                if (angle < from)
                    angle += 2 * M_PI;
                if (angle > to)
                    continue;
            }
            inside++;
        }
    return inside / 64.0;
}

// The largest coverage difference from the ideal ring, ignoring the arc's ends (caps).
static void compareRing(const char *name, CGContextRef context, double cx, double cy, double r, double w,
                        double from, double to)
{
    double worst = 0;
    for (int y = 0; y < size; y++)
        for (int x = 0; x < size; x++) {
            if (from < to) {
                double angle = atan2(y + 0.5 - cy, x + 0.5 - cx);
                if (angle < from)
                    angle += 2 * M_PI;
                double margin = (w + 2) / r;
                if (fabs(angle - from) < margin || fabs(angle - from - 2 * M_PI) < margin || fabs(angle - to) < margin)
                    continue;
            }
            worst = fmax(worst, fabs(alphaAt(context, x, y) - ringCoverage(x, y, cx, cy, r, w, from, to)));
        }
    printf("%s: largest coverage error %.3f\n", name, worst);
    if (!(worst <= 0.2)) {
        failures++;
        printf("FAIL: %s differs from its ideal outline by %.3f of a pixel's coverage (limit 0.2)\n", name, worst);
    }
}

static double microsPerStroke(void (^draw)(CGContextRef))
{
    CGContextRef context = makeContext();
    draw(context);
    int n = 200;
    double t = now();
    for (int i = 0; i < n; i++)
        draw(context);
    double micros = (now() - t) / n;
    CGContextRelease(context);
    return micros;
}

int main(void)
{
    @autoreleasepool {
        // A small ring at identity, as a spinner draws it.
        CGContextRef context = makeContext();
        CGContextSetLineWidth(context, 2);
        CGContextStrokeEllipseInRect(context, CGRectMake(41, 41, 18, 18));
        compareRing("18 point circle", context, 50, 50, 9, 2, 0, 0);
        CGContextRelease(context);

        // Tessellation follows the device size: a 5 point circle drawn 16 times larger stays round.
        context = makeContext();
        CGContextScaleCTM(context, 16, 16);
        CGContextSetLineWidth(context, 0.5);
        CGContextStrokeEllipseInRect(context, CGRectMake(1.25, 1.25, 10, 10));
        compareRing("circle under a 16x CTM", context, 100, 100, 80, 8, 0, 0);
        CGContextRelease(context);

        // A stroke wider than its curve folds over its centre: a disc, without holes.
        context = makeContext();
        CGContextSetLineWidth(context, 24);
        CGContextStrokeEllipseInRect(context, CGRectMake(92, 92, 16, 16));
        compareRing("folded circle", context, 100, 100, 8, 24, 0, 0);
        CGContextRelease(context);

        // A three-quarter arc with round caps.
        context = makeContext();
        CGContextSetLineWidth(context, 6);
        CGContextSetLineCap(context, kCGLineCapRound);
        CGContextAddArc(context, 100, 100, 60, 0, 1.5 * M_PI, false);
        CGContextStrokePath(context);
        compareRing("arc", context, 100, 100, 60, 6, 0, 1.5 * M_PI);
        // Its round caps reach half the line width beyond the ends (160,100) and (100,40).
        if (!(alphaAt(context, 160, 97) > 0.5 && alphaAt(context, 102, 40) > 0.5)) {
            failures++;
            printf("FAIL: the arc's round caps are missing\n");
        }
        CGContextRelease(context);

        // A quadratic curve covers the same pixels as its cubic equivalent.
        CGContextRef quad = makeContext(), cubic = makeContext();
        CGContextSetLineWidth(quad, 3);
        CGContextSetLineWidth(cubic, 3);
        CGContextMoveToPoint(quad, 20, 20);
        CGContextAddQuadCurveToPoint(quad, 100, 190, 180, 20);
        CGContextStrokePath(quad);
        CGContextMoveToPoint(cubic, 20, 20);
        CGContextAddCurveToPoint(cubic, 20 + 2 * 80 / 3.0, 20 + 2 * 170 / 3.0, 180 - 2 * 80 / 3.0, 20 + 2 * 170 / 3.0, 180, 20);
        CGContextStrokePath(cubic);
        double worst = 0;
        for (int y = 0; y < size; y++)
            for (int x = 0; x < size; x++)
                worst = fmax(worst, fabs(alphaAt(quad, x, y) - alphaAt(cubic, x, y)));
        printf("quadratic against cubic: largest coverage difference %.3f\n", worst);
        if (!(worst <= 0.2)) {
            failures++;
            printf("FAIL: a quadratic and its cubic equivalent differ by %.3f of a pixel's coverage\n", worst);
        }
        CGContextRelease(quad);
        CGContextRelease(cubic);

        double circle = microsPerStroke(^(CGContextRef c) {
            CGContextSetLineWidth(c, 2);
            CGContextStrokeEllipseInRect(c, CGRectMake(41, 41, 18, 18));
        });
        double rectangle = microsPerStroke(^(CGContextRef c) {
            CGContextSetLineWidth(c, 2);
            CGContextStrokeRect(c, CGRectMake(41, 41, 18, 18));
        });
        printf("BENCH 18 point circle %.0f us, rectangle %.0f us (ratio %.1f)\n", circle, rectangle, circle / rectangle);
        if (!(circle < rectangle * 30)) {
            failures++;
            printf("FAIL: stroking a small circle costs %.0f times a rectangle (limit 30)\n", circle / rectangle);
        }

        printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
        return failures != 0;
    }
}

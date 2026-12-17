// CGPathGetPathBoundingBox covers the points on the path, not the control points of its curves;
// CGPathGetBoundingBox includes them
// (https://developer.apple.com/documentation/coregraphics/cgpath/boundingboxofpath).
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void check(const char *name, CGRect box, CGFloat x, CGFloat y, CGFloat width, CGFloat height)
{
    if (fabs(box.origin.x - x) > 0.01 || fabs(box.origin.y - y) > 0.01 || fabs(box.size.width - width) > 0.01 ||
        fabs(box.size.height - height) > 0.01) {
        printf("FAIL %s: {%g, %g, %g, %g}, expected {%g, %g, %g, %g}\n", name, box.origin.x, box.origin.y,
               box.size.width, box.size.height, x, y, width, height);
        failures++;
    }
}

int main(void)
{
    // The cubic's top is at t = 0.5: 0.75 * 60 = 45.
    CGMutablePathRef cubic = CGPathCreateMutable();
    CGPathMoveToPoint(cubic, NULL, 0, 0);
    CGPathAddCurveToPoint(cubic, NULL, 0, 60, 100, 60, 100, 0);
    check("cubic path box", CGPathGetPathBoundingBox(cubic), 0, 0, 100, 45);
    check("cubic control box", CGPathGetBoundingBox(cubic), 0, 0, 100, 60);

    // The quadratic's top is at t = 0.5: 0.5 * 80 = 40.
    CGMutablePathRef quad = CGPathCreateMutable();
    CGPathMoveToPoint(quad, NULL, 10, 0);
    CGPathAddQuadCurveToPoint(quad, NULL, 30, -80, 50, 0);
    check("quad path box", CGPathGetPathBoundingBox(quad), 10, -40, 40, 40);

    // After closing, a curve starts from the subpath's first point.
    CGMutablePathRef closed = CGPathCreateMutable();
    CGPathMoveToPoint(closed, NULL, 0, 0);
    CGPathAddLineToPoint(closed, NULL, 20, 0);
    CGPathCloseSubpath(closed);
    CGPathAddCurveToPoint(closed, NULL, 0, -60, 20, -60, 20, 0);
    check("curve after close", CGPathGetPathBoundingBox(closed), 0, -45, 20, 45);

    CGMutablePathRef lines = CGPathCreateMutable();
    CGPathAddRect(lines, NULL, CGRectMake(5, 6, 7, 8));
    check("rect", CGPathGetPathBoundingBox(lines), 5, 6, 7, 8);

    CGPathRelease(cubic);
    CGPathRelease(quad);
    CGPathRelease(closed);
    CGPathRelease(lines);
    printf(failures ? "FAIL (%d)\n" : "PATH BOUNDING BOX PASS\n", failures);
    return failures != 0;
}

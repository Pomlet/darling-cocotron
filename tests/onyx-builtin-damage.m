// Copyright (C) 2026 Lubos Dolezel
// Pomlet contract: O2ContextBuiltinTakeDamage reports a box holding every pixel the context
// changed since the last call, close to what was drawn, and empty when nothing was; a window presents
// only that box. A new surface is damaged whole. Onyx2D is private: tools/run-darling-test
// --clang-flag=-Wl,-F,/darwin-root/System/Library/PrivateFrameworks --framework Onyx2D
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <Onyx2D/O2Context_builtin.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 120, H = 90 };

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

static uint32_t before[W * H];

// The changed pixels lie in the damage, which is at most `slack` pixels larger than their box per side.
static void expectDamage(const char *what, CGContextRef context, int slack)
{
    const uint32_t *pixels = CGBitmapContextGetData(context);
    int left = W, top = H, right = 0, bottom = 0;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++)
            if (pixels[y * W + x] != before[y * W + x]) {
                left = x < left ? x : left, top = y < top ? y : top;
                right = x + 1 > right ? x + 1 : right, bottom = y + 1 > bottom ? y + 1 : bottom;
            }

    O2Rect damage = O2ContextBuiltinTakeDamage((O2Context_builtin *) context);
    BOOL empty = !(damage.size.width > 0 && damage.size.height > 0);
    int dl = damage.origin.x, dt = damage.origin.y;
    int dr = damage.origin.x + damage.size.width, db = damage.origin.y + damage.size.height;
    if (left >= right) {
        if (!empty && slack == 0) {
            fprintf(stderr, "%s: nothing changed, damage %d,%d-%d,%d\n", what, dl, dt, dr, db);
            failures++;
        }
    } else if (empty || dl > left || dt > top || dr < right || db < bottom ||
               left - dl > slack || top - dt > slack || dr - right > slack || db - bottom > slack) {
        fprintf(stderr, "%s: changed %d,%d-%d,%d, damage %d,%d-%d,%d\n", what, left, top, right, bottom,
                dl, dt, dr, db);
        failures++;
    }
    memcpy(before, pixels, sizeof(before));
}

int main(void)
{
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, W, H, 8, W * 4, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CHECK([(id) context isKindOfClass: NSClassFromString(@"O2Context_builtin")]);

    O2Rect whole = O2ContextBuiltinTakeDamage((O2Context_builtin *) context);
    CHECK(whole.origin.x == 0 && whole.origin.y == 0 && whole.size.width == W && whole.size.height == H);
    memcpy(before, CGBitmapContextGetData(context), sizeof(before));
    expectDamage("nothing drawn", context, 0);

    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextFillRect(context, CGRectMake(10, 10, 20, 5));
    expectDamage("opaque rect", context, 2);

    CGContextSetRGBFillColor(context, 0, 0, 1, 0.5);
    CGContextFillEllipseInRect(context, CGRectMake(60.3, 40.6, 17, 11));
    expectDamage("translucent ellipse", context, 2);

    CGContextSetRGBStrokeColor(context, 0, 1, 0, 1);
    CGContextSetLineWidth(context, 3);
    CGContextStrokeLineSegments(context, (CGPoint[]) {{5, 80}, {40, 60}}, 2);
    expectDamage("stroke", context, 3);

    CGContextSaveGState(context);
    CGContextClipToRect(context, CGRectMake(80, 5, 12, 9));
    CGContextSetRGBFillColor(context, 1, 1, 0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, W, H));
    expectDamage("clipped fill", context, 2);

    CGFloat components[] = {1, 0, 0, 1, 0, 0, 1, 1};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, NULL, 2);
    CGContextDrawLinearGradient(context, gradient, CGPointMake(0, 0), CGPointMake(W, 0), 0);
    CGGradientRelease(gradient);
    expectDamage("clipped gradient", context, 2);
    CGContextRestoreGState(context);

    uint32_t tile[4 * 3];
    for (int i = 0; i < 12; i++)
        tile[i] = 0xFF00FF00u ^ (uint32_t) i;
    CGContextRef source = CGBitmapContextCreate(tile, 4, 3, 8, 16, space,
                                                kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGImageRef image = CGBitmapContextCreateImage(source);
    CGContextDrawImage(context, CGRectMake(100, 70, 4, 3), image);
    expectDamage("pixel-aligned image", context, 0);
    CGContextDrawImage(context, CGRectMake(50.5, 20.25, 9, 7), image);
    expectDamage("scaled image", context, 2);
    CGImageRelease(image);
    CGContextRelease(source);

    CGContextClearRect(context, CGRectMake(12, 11, 3, 2));
    expectDamage("clear", context, 2);

    CGContextSetRGBFillColor(context, 0, 0, 0, 1);
    CGContextSelectFont(context, "Helvetica", 14, kCGEncodingMacRoman);
    CGContextShowTextAtPoint(context, 20, 30, "Damage", 6);
    expectDamage("text", context, 2);

    CGLayerRef layer = CGLayerCreateWithContext(context, CGSizeMake(10, 10), NULL);
    CGContextRef layerContext = CGLayerGetContext(layer);
    CGContextSetRGBFillColor(layerContext, 0, 1, 1, 1);
    CGContextFillRect(layerContext, CGRectMake(0, 0, 10, 10));
    CGContextDrawLayerAtPoint(context, CGPointMake(30, 50), layer);
    CGLayerRelease(layer);
    expectDamage("layer", context, 2);

    CGContextBeginTransparencyLayer(context, NULL);
    CGContextSetRGBFillColor(context, 1, 0, 1, 1);
    CGContextFillRect(context, CGRectMake(90, 60, 6, 6));
    CGContextEndTransparencyLayer(context);
    // The layer is the size of the context and is composited whole.
    expectDamage("transparency layer", context, W);

    CGContextRelease(context);
    CGColorSpaceRelease(space);
    printf("%s\n", failures ? "FAILED" : "PASS");
    return failures != 0;
}

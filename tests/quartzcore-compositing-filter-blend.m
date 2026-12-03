// Copyright (C) 2026 Lubos Dolezel
//
// Pomlet contract: a layer's compositingFilter naming a blend mode composites the layer with it, whether it is
// the filter name, a CAFilter of that type or a Core Image filter (CIMultiplyBlendMode). A light blue
// multiplied over black stays black and over white shows the blue, as a text selection does. Without a filter
// the layer covers what is under it.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

static int failures;

static void pixel(CGContextRef context, int x, int y, unsigned char out[3])
{
    unsigned char *data = CGBitmapContextGetData(context);
    size_t row = CGBitmapContextGetBytesPerRow(context);
    // Rows are stored from the top; y counts from the bottom as the context does.
    unsigned char *p = data + (CGBitmapContextGetHeight(context) - 1 - y) * row + x * 4;
    out[0] = p[0], out[1] = p[1], out[2] = p[2];
}

static void check(NSString *label, id filter, const unsigned char overBlack[3], const unsigned char overWhite[3])
{
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 40, 20, 8, 160, space, kCGImageAlphaPremultipliedLast);
    CALayer *root = [CALayer layer];
    CALayer *black = [CALayer layer];
    CALayer *selection = [CALayer layer];
    CGFloat blue[] = {198 / 255.0, 224 / 255.0, 1, 1}, white[] = {1, 1, 1, 1}, dark[] = {0, 0, 0, 1};
    CGColorRef blueColor = CGColorCreate(space, blue), whiteColor = CGColorCreate(space, white),
               darkColor = CGColorCreate(space, dark);

    root.frame = CGRectMake(0, 0, 40, 20);
    root.backgroundColor = whiteColor;
    black.frame = CGRectMake(0, 0, 20, 20);
    black.backgroundColor = darkColor;
    selection.frame = CGRectMake(0, 0, 40, 20);
    selection.backgroundColor = blueColor;
    selection.compositingFilter = filter;
    [root addSublayer:black];
    [root addSublayer:selection];
    [root renderInContext:context];

    unsigned char a[3], b[3];
    pixel(context, 10, 10, a);
    pixel(context, 30, 10, b);
    for (int i = 0; i < 3; i++)
        if (abs(a[i] - overBlack[i]) > 2 || abs(b[i] - overWhite[i]) > 2) {
            printf("FAIL %s: over black %d,%d,%d over white %d,%d,%d\n", [label UTF8String], a[0], a[1], a[2], b[0],
                   b[1], b[2]);
            failures++;
            break;
        }

    CGColorRelease(blueColor);
    CGColorRelease(whiteColor);
    CGColorRelease(darkColor);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
}

int main(void)
{
    @autoreleasepool {
        const unsigned char black[3] = {0, 0, 0}, blue[3] = {198, 224, 255};

        check(@"none", nil, blue, blue);
        check(@"string", @"multiplyBlendMode", black, blue);
        check(@"CAFilter", [CAFilter filterWithType:@"multiplyBlendMode"], black, blue);
        Class ciFilter = NSClassFromString(@"CIFilter");
        if (ciFilter != Nil)
            check(@"CIFilter", [ciFilter filterWithName:@"CIMultiplyBlendMode"], black, blue);
        else
            printf("SKIP CIFilter: Core Image is not loaded\n");
        check(@"unknown filter", @"noSuchBlendMode", blue, blue);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}

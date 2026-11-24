/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <QuartzCore/CAShapeLayer.h>
#import "CAKeyedCoding.h"
#import "CALayerInternal.h"
#include <math.h>

NSString *const kCAFillRuleNonZero = @"non-zero";
NSString *const kCAFillRuleEvenOdd = @"even-odd";
NSString *const kCALineJoinMiter = @"miter";
NSString *const kCALineJoinRound = @"round";
NSString *const kCALineJoinBevel = @"bevel";
NSString *const kCALineCapButt = @"butt";
NSString *const kCALineCapRound = @"round";
NSString *const kCALineCapSquare = @"square";

static void replaceColor(CGColorRef *slot, CGColorRef value) {
    if (*slot == value)
        return;
    if (value)
        CGColorRetain(value);
    if (*slot)
        CGColorRelease(*slot);
    *slot = value;
}

@implementation CAShapeLayer

- (void) _setShapeDefaults {
    NS_EXTRA(CAShapeLayer, self)->_fillColor = CGColorCreateGenericRGB(0, 0, 0, 1);
    NS_EXTRA(CAShapeLayer, self)->_fillRule = [kCAFillRuleNonZero copy];
    NS_EXTRA(CAShapeLayer, self)->_strokeEnd = 1;
    NS_EXTRA(CAShapeLayer, self)->_lineWidth = 1;
    NS_EXTRA(CAShapeLayer, self)->_miterLimit = 10;
    NS_EXTRA(CAShapeLayer, self)->_lineCap = [kCALineCapButt copy];
    NS_EXTRA(CAShapeLayer, self)->_lineJoin = [kCALineJoinMiter copy];
    NS_EXTRA(CALayer, self)->_needsDisplay = YES;
}

- init {
    self = [super init];
    if (self != nil)
        [self _setShapeDefaults];
    return self;
}

// Keys are written only when they differ from the defaults.
- (void) _encodeAttributes: (CAArchiveWriter *) w {
    [super _encodeAttributes: w];
    if (NS_EXTRA(CAShapeLayer, self)->_path != NULL)
        [w encodePath: NS_EXTRA(CAShapeLayer, self)->_path forKey: @"path"];
    if (NS_EXTRA(CAShapeLayer, self)->_fillColor != NULL && !(CGColorGetNumberOfComponents(NS_EXTRA(CAShapeLayer, self)->_fillColor) == 4 &&
                                CGColorGetComponents(NS_EXTRA(CAShapeLayer, self)->_fillColor)[0] == 0 &&
                                CGColorGetComponents(NS_EXTRA(CAShapeLayer, self)->_fillColor)[1] == 0 &&
                                CGColorGetComponents(NS_EXTRA(CAShapeLayer, self)->_fillColor)[2] == 0 &&
                                CGColorGetComponents(NS_EXTRA(CAShapeLayer, self)->_fillColor)[3] == 1))
        [w encodeColor: NS_EXTRA(CAShapeLayer, self)->_fillColor forKey: @"fillColor"];
    if (![NS_EXTRA(CAShapeLayer, self)->_fillRule isEqualToString: kCAFillRuleNonZero])
        [w encodeObject: NS_EXTRA(CAShapeLayer, self)->_fillRule forKey: @"fillRule"];
    if (NS_EXTRA(CAShapeLayer, self)->_strokeColor != NULL)
        [w encodeColor: NS_EXTRA(CAShapeLayer, self)->_strokeColor forKey: @"strokeColor"];
    if (NS_EXTRA(CAShapeLayer, self)->_strokeStart != 0)
        [w encodeDouble: NS_EXTRA(CAShapeLayer, self)->_strokeStart forKey: @"strokeStart"];
    if (NS_EXTRA(CAShapeLayer, self)->_strokeEnd != 1)
        [w encodeDouble: NS_EXTRA(CAShapeLayer, self)->_strokeEnd forKey: @"strokeEnd"];
    if (NS_EXTRA(CAShapeLayer, self)->_lineWidth != 1)
        [w encodeDouble: NS_EXTRA(CAShapeLayer, self)->_lineWidth forKey: @"lineWidth"];
    if (NS_EXTRA(CAShapeLayer, self)->_miterLimit != 10)
        [w encodeDouble: NS_EXTRA(CAShapeLayer, self)->_miterLimit forKey: @"miterLimit"];
    if (![NS_EXTRA(CAShapeLayer, self)->_lineCap isEqualToString: kCALineCapButt])
        [w encodeObject: NS_EXTRA(CAShapeLayer, self)->_lineCap forKey: @"lineCap"];
    if (![NS_EXTRA(CAShapeLayer, self)->_lineJoin isEqualToString: kCALineJoinMiter])
        [w encodeObject: NS_EXTRA(CAShapeLayer, self)->_lineJoin forKey: @"lineJoin"];
    if (NS_EXTRA(CAShapeLayer, self)->_lineDashPhase != 0)
        [w encodeDouble: NS_EXTRA(CAShapeLayer, self)->_lineDashPhase forKey: @"lineDashPhase"];
    if (NS_EXTRA(CAShapeLayer, self)->_lineDashPattern != nil)
        [w encodeArray: NS_EXTRA(CAShapeLayer, self)->_lineDashPattern forKey: @"lineDashPattern"];
}

- (void) _decodeAttributes: (CAArchiveReader *) r {
    [self _setShapeDefaults];
    [super _decodeAttributes: r];
    CGPathRef path = [r copyPathForKey: @"path"];
    if (path != NULL) {
        [self setPath: path];
        CGPathRelease(path);
    }
    CGColorRef color = [r copyColorForKey: @"fillColor"];
    if (color != NULL) {
        [self setFillColor: color];
        CGColorRelease(color);
    }
    color = [r copyColorForKey: @"strokeColor"];
    if (color != NULL) {
        [self setStrokeColor: color];
        CGColorRelease(color);
    }
    NSString *string = [r decodeStringForKey: @"fillRule"];
    if (string != nil)
        [self setFillRule: string];
    string = [r decodeStringForKey: @"lineCap"];
    if (string != nil)
        [self setLineCap: string];
    string = [r decodeStringForKey: @"lineJoin"];
    if (string != nil)
        [self setLineJoin: string];
    double real;
    if ([r decodeDouble: &real forKey: @"strokeStart"])
        NS_EXTRA(CAShapeLayer, self)->_strokeStart = real;
    if ([r decodeDouble: &real forKey: @"strokeEnd"])
        NS_EXTRA(CAShapeLayer, self)->_strokeEnd = real;
    if ([r decodeDouble: &real forKey: @"lineWidth"])
        NS_EXTRA(CAShapeLayer, self)->_lineWidth = real;
    if ([r decodeDouble: &real forKey: @"miterLimit"])
        NS_EXTRA(CAShapeLayer, self)->_miterLimit = real;
    if ([r decodeDouble: &real forKey: @"lineDashPhase"])
        NS_EXTRA(CAShapeLayer, self)->_lineDashPhase = real;
    NSArray *pattern = [r decodeArrayForKey: @"lineDashPattern"];
    if (pattern != nil)
        [self setLineDashPattern: pattern];
}

- initWithLayer: (id) layer {
    self = [super initWithLayer: layer];
    if (self != nil)
        [self _setShapeDefaults];
    return self;
}

- (void) dealloc {
    if (NS_EXTRA(CAShapeLayer, self)->_path)
        CGPathRelease(NS_EXTRA(CAShapeLayer, self)->_path);
    if (NS_EXTRA(CAShapeLayer, self)->_fillColor)
        CGColorRelease(NS_EXTRA(CAShapeLayer, self)->_fillColor);
    if (NS_EXTRA(CAShapeLayer, self)->_strokeColor)
        CGColorRelease(NS_EXTRA(CAShapeLayer, self)->_strokeColor);
    [NS_EXTRA(CAShapeLayer, self)->_fillRule release];
    [NS_EXTRA(CAShapeLayer, self)->_lineCap release];
    [NS_EXTRA(CAShapeLayer, self)->_lineJoin release];
    [NS_EXTRA(CAShapeLayer, self)->_lineDashPattern release];
    CGImageRelease(NS_EXTRA(CAShapeLayer, self)->_raster);
    [super dealloc];
}

- (CGPathRef) path {
    return NS_EXTRA(CAShapeLayer, self)->_path;
}

- (void) setPath: (CGPathRef) path {
    CGPathRef copy = path ? CGPathCreateCopy(path) : NULL;
    if (NS_EXTRA(CAShapeLayer, self)->_path)
        CGPathRelease(NS_EXTRA(CAShapeLayer, self)->_path);
    NS_EXTRA(CAShapeLayer, self)->_path = copy;
    [self setNeedsDisplay];
}

- (CGColorRef) fillColor {
    return NS_EXTRA(CAShapeLayer, self)->_fillColor;
}

- (void) setFillColor: (CGColorRef) color {
    replaceColor(&NS_EXTRA(CAShapeLayer, self)->_fillColor, color);
    [self setNeedsDisplay];
}

- (NSString *) fillRule {
    return NS_EXTRA(CAShapeLayer, self)->_fillRule;
}

- (void) setFillRule: (NSString *) rule {
    rule = [rule copy];
    [NS_EXTRA(CAShapeLayer, self)->_fillRule release];
    NS_EXTRA(CAShapeLayer, self)->_fillRule = rule;
    [self setNeedsDisplay];
}

- (CGColorRef) strokeColor {
    return NS_EXTRA(CAShapeLayer, self)->_strokeColor;
}

- (void) setStrokeColor: (CGColorRef) color {
    replaceColor(&NS_EXTRA(CAShapeLayer, self)->_strokeColor, color);
    [self setNeedsDisplay];
}

- (CGFloat) strokeStart {
    return NS_EXTRA(CAShapeLayer, self)->_strokeStart;
}

- (void) setStrokeStart: (CGFloat) value {
    NS_EXTRA(CAShapeLayer, self)->_strokeStart = value;
    [self setNeedsDisplay];
}

- (CGFloat) strokeEnd {
    return NS_EXTRA(CAShapeLayer, self)->_strokeEnd;
}

- (void) setStrokeEnd: (CGFloat) value {
    NS_EXTRA(CAShapeLayer, self)->_strokeEnd = value;
    [self setNeedsDisplay];
}

- (CGFloat) lineWidth {
    return NS_EXTRA(CAShapeLayer, self)->_lineWidth;
}

- (void) setLineWidth: (CGFloat) value {
    NS_EXTRA(CAShapeLayer, self)->_lineWidth = value;
    [self setNeedsDisplay];
}

- (CGFloat) miterLimit {
    return NS_EXTRA(CAShapeLayer, self)->_miterLimit;
}

- (void) setMiterLimit: (CGFloat) value {
    NS_EXTRA(CAShapeLayer, self)->_miterLimit = value;
    [self setNeedsDisplay];
}

- (NSString *) lineCap {
    return NS_EXTRA(CAShapeLayer, self)->_lineCap;
}

- (void) setLineCap: (NSString *) cap {
    cap = [cap copy];
    [NS_EXTRA(CAShapeLayer, self)->_lineCap release];
    NS_EXTRA(CAShapeLayer, self)->_lineCap = cap;
    [self setNeedsDisplay];
}

- (NSString *) lineJoin {
    return NS_EXTRA(CAShapeLayer, self)->_lineJoin;
}

- (void) setLineJoin: (NSString *) join {
    join = [join copy];
    [NS_EXTRA(CAShapeLayer, self)->_lineJoin release];
    NS_EXTRA(CAShapeLayer, self)->_lineJoin = join;
    [self setNeedsDisplay];
}

- (CGFloat) lineDashPhase {
    return NS_EXTRA(CAShapeLayer, self)->_lineDashPhase;
}

- (void) setLineDashPhase: (CGFloat) value {
    NS_EXTRA(CAShapeLayer, self)->_lineDashPhase = value;
    [self setNeedsDisplay];
}

- (NSArray *) lineDashPattern {
    return NS_EXTRA(CAShapeLayer, self)->_lineDashPattern;
}

- (void) setLineDashPattern: (NSArray *) pattern {
    pattern = [pattern copy];
    [NS_EXTRA(CAShapeLayer, self)->_lineDashPattern release];
    NS_EXTRA(CAShapeLayer, self)->_lineDashPattern = pattern;
    [self setNeedsDisplay];
}

- (BOOL) _drawsOwnContent {
    return YES;
}

// a shape layer's path is not clipped to its bounds, which
// are often empty, so the renderers do not draw bounds-sized contents for it.
// -display marks the image -_contentsForRendering: returns stale, and that image
// covers the bounds and the path's extent with what -drawInContext: draws.
// QUIRK: contents set on a layer with a path are not drawn.
#define MAX_RASTER_DIMENSION 16384

static CGRect shapeExtent(CAShapeLayer *layer, CGRect bounds) {
    CGPathRef path = NS_EXTRA(CAShapeLayer, layer)->_path;
    CGRect extent = CGPathGetBoundingBox(path);

    if (NS_EXTRA(CAShapeLayer, layer)->_strokeColor != NULL &&
        NS_EXTRA(CAShapeLayer, layer)->_lineWidth > 0) {
        // The control-point box plus the miter or square-cap allowance
        // contains the stroke.
        CGFloat width = NS_EXTRA(CAShapeLayer, layer)->_lineWidth;
        CGFloat margin = width / 2;
        if ([NS_EXTRA(CAShapeLayer, layer)->_lineJoin isEqualToString: kCALineJoinMiter])
            margin *= MAX(1, NS_EXTRA(CAShapeLayer, layer)->_miterLimit);
        if ([NS_EXTRA(CAShapeLayer, layer)->_lineCap isEqualToString: kCALineCapSquare])
            margin = MAX(margin, width / 2 * M_SQRT2);
        extent = CGRectInset(extent, -margin, -margin);
    }

    if (!CGRectIsEmpty(bounds))
        extent = CGRectIsNull(extent) ? bounds : CGRectUnion(extent, bounds);
    if ([layer masksToBounds])
        extent = CGRectIntersection(extent, bounds);
    return extent;
}

static CGImageRef createShapeRaster(CAShapeLayer *layer, CGRect bounds, CGFloat scale,
                                    BOOL flipped, CGRect *rect)
{
    CGRect extent = shapeExtent(layer, bounds);

    if (CGRectIsNull(extent) || CGRectIsEmpty(extent) || CGRectIsInfinite(extent) ||
        !isfinite(extent.origin.x) || !isfinite(extent.origin.y) ||
        !isfinite(extent.size.width) || !isfinite(extent.size.height))
        return NULL;

    // Whole pixels, so the image lands on the pixels the bounds-sized contents
    // would.
    double left = floor(extent.origin.x * scale), bottom = floor(extent.origin.y * scale);
    double right = ceil(CGRectGetMaxX(extent) * scale), top = ceil(CGRectGetMaxY(extent) * scale);
    double width = right - left, height = top - bottom;
    if (!(width >= 1 && height >= 1) || width > MAX_RASTER_DIMENSION ||
        height > MAX_RASTER_DIMENSION)
        return NULL;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(
            NULL, (size_t) width, (size_t) height, 8, 0, colorSpace,
            kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(colorSpace);
    if (context == NULL)
        return NULL;

    *rect = CGRectMake(left / scale, bottom / scale, width / scale, height / scale);
    CGContextClearRect(context, CGRectMake(0, 0, width, height));
    // As -[CALayer display] draws: the image edge at the bounds origin is its
    // bottom, or its top when the layer's content is flipped.
    if (flipped) {
        CGContextTranslateCTM(context, 0, height);
        CGContextScaleCTM(context, 1, -1);
    }
    CGContextScaleCTM(context, scale, scale);
    CGContextTranslateCTM(context, -rect->origin.x, -rect->origin.y);
    [layer drawInContext: context];

    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

- (void) display {
    if (NS_EXTRA(CAShapeLayer, self)->_path == NULL) {
        [super display];
        return;
    }
    NS_EXTRA(CAShapeLayer, self)->_rasterValid = NO;
}

- (id) _contentsForRendering: (CGRect *) rect {
    if (NS_EXTRA(CAShapeLayer, self)->_path == NULL)
        return [super _contentsForRendering: rect];

    CGRect bounds = [self bounds];
    CGFloat scale = [self contentsScale];
    if (!isfinite(scale) || scale <= 0)
        scale = 1;
    BOOL flipped = [self contentsAreFlipped];

    if (!NS_EXTRA(CAShapeLayer, self)->_rasterValid ||
        !CGRectEqualToRect(bounds, NS_EXTRA(CAShapeLayer, self)->_rasterBounds) ||
        scale != NS_EXTRA(CAShapeLayer, self)->_rasterScale ||
        flipped != NS_EXTRA(CAShapeLayer, self)->_rasterFlipped) {
        CGRect rasterRect = CGRectZero;
        CGImageRef raster = createShapeRaster(self, bounds, scale, flipped, &rasterRect);

        CGImageRelease(NS_EXTRA(CAShapeLayer, self)->_raster);
        NS_EXTRA(CAShapeLayer, self)->_raster = raster;
        NS_EXTRA(CAShapeLayer, self)->_rasterRect = rasterRect;
        NS_EXTRA(CAShapeLayer, self)->_rasterBounds = bounds;
        NS_EXTRA(CAShapeLayer, self)->_rasterScale = scale;
        NS_EXTRA(CAShapeLayer, self)->_rasterFlipped = flipped;
        NS_EXTRA(CAShapeLayer, self)->_rasterValid = YES;
    }

    // *rect is relative to the bounds corner.
    *rect = CGRectOffset(NS_EXTRA(CAShapeLayer, self)->_rasterRect, -bounds.origin.x,
                         -bounds.origin.y);
    return (id) NS_EXTRA(CAShapeLayer, self)->_raster;
}

// The path is in layer coordinates. Fill first, then stroke on top.
- (void) drawInContext: (CGContextRef) context {
    [super drawInContext: context];

    if (NS_EXTRA(CAShapeLayer, self)->_path == NULL)
        return;

    CGContextSaveGState(context);

    if (NS_EXTRA(CAShapeLayer, self)->_fillColor != NULL) {
        CGContextAddPath(context, NS_EXTRA(CAShapeLayer, self)->_path);
        CGContextSetFillColorWithColor(context, NS_EXTRA(CAShapeLayer, self)->_fillColor);
        if ([NS_EXTRA(CAShapeLayer, self)->_fillRule isEqualToString: kCAFillRuleEvenOdd])
            CGContextEOFillPath(context);
        else
            CGContextFillPath(context);
    }

    // Trimming to strokeStart/strokeEnd isn't implemented, but an empty range
    // (e.g. the 0/0 start of a "draw the outline" animation) strokes nothing.
    if (NS_EXTRA(CAShapeLayer, self)->_strokeColor != NULL && NS_EXTRA(CAShapeLayer, self)->_lineWidth > 0 &&
        MIN(NS_EXTRA(CAShapeLayer, self)->_strokeEnd, 1) > MAX(NS_EXTRA(CAShapeLayer, self)->_strokeStart, 0)) {
        CGLineCap cap = kCGLineCapButt;
        if ([NS_EXTRA(CAShapeLayer, self)->_lineCap isEqualToString: kCALineCapRound])
            cap = kCGLineCapRound;
        else if ([NS_EXTRA(CAShapeLayer, self)->_lineCap isEqualToString: kCALineCapSquare])
            cap = kCGLineCapSquare;

        CGLineJoin join = kCGLineJoinMiter;
        if ([NS_EXTRA(CAShapeLayer, self)->_lineJoin isEqualToString: kCALineJoinRound])
            join = kCGLineJoinRound;
        else if ([NS_EXTRA(CAShapeLayer, self)->_lineJoin isEqualToString: kCALineJoinBevel])
            join = kCGLineJoinBevel;

        CGContextAddPath(context, NS_EXTRA(CAShapeLayer, self)->_path);
        CGContextSetStrokeColorWithColor(context, NS_EXTRA(CAShapeLayer, self)->_strokeColor);
        CGContextSetLineWidth(context, NS_EXTRA(CAShapeLayer, self)->_lineWidth);
        CGContextSetMiterLimit(context, NS_EXTRA(CAShapeLayer, self)->_miterLimit);
        CGContextSetLineCap(context, cap);
        CGContextSetLineJoin(context, join);

        NSUInteger count = [NS_EXTRA(CAShapeLayer, self)->_lineDashPattern count];
        if (count > 0) {
            CGFloat lengths[count];
            for (NSUInteger i = 0; i < count; i++)
                lengths[i] = [[NS_EXTRA(CAShapeLayer, self)->_lineDashPattern objectAtIndex: i] doubleValue];
            CGContextSetLineDash(context, NS_EXTRA(CAShapeLayer, self)->_lineDashPhase, lengths, count);
        }

        CGContextStrokePath(context);
    }

    CGContextRestoreGState(context);
}

@end

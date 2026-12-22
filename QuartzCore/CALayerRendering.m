/*
 * This file is part of Darling.
 *
 * Copyright (C) 2026 Darling developers
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Darling is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Darling.  If not, see <http://www.gnu.org/licenses/>.
 */

// Draws a layer tree into a CoreGraphics context, for
// -[CALayer renderInContext:] and for software layer contexts, which composite
// layer-backed views into the window's own bitmap. It follows CARenderer's
// geometry: a layer's background, contents and border lie in its bounds, in its
// own coordinates, and each sublayer is placed by its position, anchor point,
// transform and the superlayer's sublayerTransform. Opacity below 1 groups the
// finished subtree when allowsGroupOpacity is set, so overlapping sublayers do
// not show through each other.
//
// QUIRK: only the affine part of 3D transforms is drawn, IOSurface contents and
// layers that draw their own GL content (CAMetalLayer) are drawn only by the GL
// renderer, and parts of contentsRect outside the unit square stay empty
// instead of repeating the edge pixels.

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/NSArray.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CATransformLayer.h>
#import "CAFilter.h"
#import "CALayerInternal.h"
#import <Onyx2D/O2Image.h>
#include <math.h>

typedef struct {
    // NULL draws the model values; otherwise the values animations give then.
    const CFTimeInterval *time;
    NSArray *excludedLayers;
} CALayerRenderPass;

static CALayerFrameValues layerValues(CALayer *layer, const CALayerRenderPass *pass) {
    if (pass->time != NULL)
        return CARendererSampleLayer(layer, *pass->time);

    CALayerFrameValues values;
    values.anchorPoint = layer.anchorPoint;
    values.position = layer.position;
    values.bounds = layer.bounds;
    values.opacity = layer.opacity;
    values.contentsRect = layer.contentsRect;
    return values;
}

static void addRoundedRect(CGContextRef context, CALayer *layer, CGRect rect, CGFloat radius) {
    CGPathRef path = CARendererCreateRoundedRectPath(layer, rect, radius);

    CGContextAddPath(context, path);
    CGPathRelease(path);
}

static void drawBackground(CALayer *layer, CGContextRef context, CGRect bounds) {
    CGColorRef color = layer.backgroundColor;

    if (color == NULL || CGRectIsEmpty(bounds))
        return;

    CGContextBeginPath(context);
    addRoundedRect(context, layer, bounds, layer.cornerRadius);
    CGContextSetFillColorWithColor(context, color);
    CGContextFillPath(context);
}

static void drawBorder(CALayer *layer, CGContextRef context, CGRect bounds) {
    CGFloat width = layer.borderWidth;
    CGColorRef color = layer.borderColor;

    if (!(width > 0) || color == NULL || CGRectIsEmpty(bounds))
        return;

    CGRect inner = CGRectInset(bounds, width, width);
    if (inner.size.width < 0 || inner.size.height < 0)
        inner = CGRectMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds), 0, 0);

    // The band between the outline and the outline inset by the width, as
    // CARenderer draws it.
    CGContextBeginPath(context);
    addRoundedRect(context, layer, bounds, layer.cornerRadius);
    addRoundedRect(context, layer, inner, fmax(0, layer.cornerRadius - width));
    CGContextSetFillColorWithColor(context, color);
    CGContextEOFillPath(context);
}

static CGInterpolationQuality interpolationForFilter(NSString *filter) {
    return [filter isEqualToString: kCAFilterNearest] ? kCGInterpolationNone
                                                      : kCGInterpolationDefault;
}

static void drawContentsPart(CALayer *layer, CGContextRef context, CGImageRef image, CGRect part, CGRect rect);

static void drawContents(CALayer *layer, CGContextRef context, CGRect bounds, CGRect part) {
    CGRect rect = CGRectMake(0, 0, bounds.size.width, bounds.size.height);
    id contents = [layer _contentsForRendering: &rect];

    if (contents == nil || CFGetTypeID((CFTypeRef) contents) != CGImageGetTypeID())
        return;

    CGImageRef image = (CGImageRef) contents;
    size_t pixelsWide = CGImageGetWidth(image);
    size_t pixelsHigh = CGImageGetHeight(image);
    part = CGRectStandardize(part);
    if (pixelsWide == 0 || pixelsHigh == 0 || !(part.size.width > 0) ||
        !(part.size.height > 0))
        return;

    CGFloat scale = layer.contentsScale > 0 ? layer.contentsScale : 1;
    CGSize partSize = CGSizeMake(part.size.width * pixelsWide / scale,
                                 part.size.height * pixelsHigh / scale);
    rect = CARendererContentsRectForGravity(layer.contentsGravity, rect, partSize);
    rect = CGRectOffset(rect, bounds.origin.x, bounds.origin.y);

    // contentsCenter, in the unit coordinates of the part, splits the contents into nine parts, as
    // CARenderer draws them: the corners keep their size in points, the edges stretch along their
    // length and the centre both ways. Corners that do not fit shrink in proportion.
    // Test: tests/appkit/LayerContentsCenter.m
    CGRect unit = CGRectMake(0, 0, 1, 1);
    CGRect center = CGRectIntersection(CGRectStandardize(layer.contentsCenter), unit);
    if (CGRectIsNull(center) || CGRectEqualToRect(center, unit)) {
        drawContentsPart(layer, context, image, part, rect);
        return;
    }

    CGFloat leftFixed = center.origin.x * partSize.width;
    CGFloat rightFixed = (1 - CGRectGetMaxX(center)) * partSize.width;
    CGFloat bottomFixed = center.origin.y * partSize.height;
    CGFloat topFixed = (1 - CGRectGetMaxY(center)) * partSize.height;
    if (leftFixed + rightFixed > rect.size.width) {
        CGFloat shrink = rect.size.width / (leftFixed + rightFixed);
        leftFixed *= shrink;
        rightFixed *= shrink;
    }
    if (bottomFixed + topFixed > rect.size.height) {
        CGFloat shrink = rect.size.height / (bottomFixed + topFixed);
        bottomFixed *= shrink;
        topFixed *= shrink;
    }

    // Where the parts begin and end across (x) and up (y) the rectangle, and the unit coordinates
    // of the contents (s, v) that go with them.
    const CGFloat x[4] = {CGRectGetMinX(rect), CGRectGetMinX(rect) + leftFixed, CGRectGetMaxX(rect) - rightFixed,
                          CGRectGetMaxX(rect)};
    const CGFloat y[4] = {CGRectGetMinY(rect), CGRectGetMinY(rect) + bottomFixed, CGRectGetMaxY(rect) - topFixed,
                          CGRectGetMaxY(rect)};
    const CGFloat s[4] = {CGRectGetMinX(part), CGRectGetMinX(part) + center.origin.x * part.size.width,
                          CGRectGetMinX(part) + CGRectGetMaxX(center) * part.size.width, CGRectGetMaxX(part)};
    const CGFloat v[4] = {CGRectGetMinY(part), CGRectGetMinY(part) + center.origin.y * part.size.height,
                          CGRectGetMinY(part) + CGRectGetMaxY(center) * part.size.height, CGRectGetMaxY(part)};

    for (int row = 0; row < 3; row++) {
        for (int column = 0; column < 3; column++) {
            if (!(x[column + 1] > x[column] && y[row + 1] > y[row] && s[column + 1] > s[column] && v[row + 1] > v[row]))
                continue;
            drawContentsPart(layer, context, image,
                             CGRectMake(s[column], v[row], s[column + 1] - s[column], v[row + 1] - v[row]),
                             CGRectMake(x[column], y[row], x[column + 1] - x[column], y[row + 1] - y[row]));
        }
    }
}

// Draws the part of the image (in its unit coordinates) into rect.
static void drawContentsPart(CALayer *layer, CGContextRef context, CGImageRef image, CGRect part, CGRect rect) {
    size_t pixelsWide = CGImageGetWidth(image);
    size_t pixelsHigh = CGImageGetHeight(image);

    // Unit y = 0 is the image edge at the bounds origin: its bottom, or its top
    // in a layer that is flipped on screen. The image itself stays upright.
    BOOL flipped = [layer contentsAreFlipped];
    CGRect visible = CGRectIntersection(part, CGRectMake(0, 0, 1, 1));
    if (CGRectIsNull(visible) || CGRectIsEmpty(visible) || CGRectIsEmpty(rect))
        return;

    CGImageRef cropped = NULL;
    if (!CGRectEqualToRect(visible, CGRectMake(0, 0, 1, 1))) {
        CGFloat top = flipped ? visible.origin.y : 1 - CGRectGetMaxY(visible);
        CGRect pixels = CGRectIntegral(CGRectMake(visible.origin.x * pixelsWide,
                                                  top * pixelsHigh,
                                                  visible.size.width * pixelsWide,
                                                  visible.size.height * pixelsHigh));
        cropped = CGImageCreateWithImageInRect(image, pixels);
        if (cropped == NULL)
            return;

        image = cropped;
        rect = CGRectMake(rect.origin.x + (visible.origin.x - part.origin.x) /
                                                  part.size.width * rect.size.width,
                          rect.origin.y + (visible.origin.y - part.origin.y) /
                                                  part.size.height * rect.size.height,
                          rect.size.width * visible.size.width / part.size.width,
                          rect.size.height * visible.size.height / part.size.height);
    }

    // Contents within a pixel of their own size, as a backing store of fractional bounds is, are drawn at
    // that size on whole pixels: crisp, and copied rather than resampled.
    CGAffineTransform ctm = CGContextGetCTM(context);
    CGRect onDevice = CGContextConvertRectToDeviceSpace(context, rect);
    if (ctm.b == 0 && ctm.c == 0 && fabs(onDevice.size.width - CGImageGetWidth(image)) < 1 &&
        fabs(onDevice.size.height - CGImageGetHeight(image)) < 1) {
        onDevice = CGRectMake(round(onDevice.origin.x), round(onDevice.origin.y), CGImageGetWidth(image),
                              CGImageGetHeight(image));
        rect = CGContextConvertRectToUserSpace(context, onDevice);
    }

    CGSize device = CGContextConvertSizeToDeviceSpace(context, rect.size);
    BOOL magnifies = fabs(device.width) > CGImageGetWidth(image) ||
                     fabs(device.height) > CGImageGetHeight(image);

    CGContextSaveGState(context);
    CGContextSetInterpolationQuality(context, interpolationForFilter(
            magnifies ? layer.magnificationFilter : layer.minificationFilter));
    if (flipped) {
        CGContextTranslateCTM(context, 0, 2 * rect.origin.y + rect.size.height);
        CGContextScaleCTM(context, 1, -1);
    }
    // Contents do not change once set, so the pixels drawn can be limited to those that are not clear.
    if (CFGetTypeID((CFTypeRef) image) == CGImageGetTypeID())
        O2ImageIsOpaque((O2ImageRef) image);
    CGContextDrawImage(context, rect, image);
    CGContextRestoreGState(context);

    if (cropped != NULL)
        CGImageRelease(cropped);
}

// Maps the child's coordinates into its superlayer's (after the superlayer's
// sublayerTransform), as CARenderer's matrix does.
static CGAffineTransform sublayerPlacement(CALayer *child, const CALayerFrameValues *values) {
    CGRect bounds = values->bounds;
    CGAffineTransform placement = CGAffineTransformMakeTranslation(
            -bounds.origin.x - values->anchorPoint.x * bounds.size.width,
            -bounds.origin.y - values->anchorPoint.y * bounds.size.height);
    if (child.geometryFlipped)
        placement = CGAffineTransformConcat(CGAffineTransformMake(1, 0, 0, -1, 0, 2 * bounds.origin.y + bounds.size.height),
                                            placement);
    placement = CGAffineTransformConcat(placement, CATransform3DGetAffineTransform(child.transform));
    return CGAffineTransformConcat(placement, CGAffineTransformMakeTranslation(values->position.x, values->position.y));
}

static void placeSublayer(CGContextRef context, CALayer *child, const CALayerFrameValues *values) {
    CGContextConcatCTM(context, sublayerPlacement(child, values));
}

static BOOL hasPlainContents(CALayer *layer) {
    static IMP plainContents;
    if (plainContents == NULL)
        plainContents = [CALayer instanceMethodForSelector: @selector(_contentsForRendering:)];
    return [layer methodForSelector: @selector(_contentsForRendering:)] == plainContents;
}

// The rect a sublayer draws within, in its superlayer's coordinates: its frame, or CGRectInfinite
// when its sublayers or contents can draw outside it.
static CGRect drawnFrame(CALayer *child, const CALayerFrameValues *values) {
    if (!child.masksToBounds || [child isKindOfClass: [CATransformLayer class]]) {
        if ([child.sublayers count] != 0)
            return CGRectInfinite;

        // Shape layers and layer hosts give contents of their own extent.
        if (!hasPlainContents(child))
            return CGRectInfinite;

        NSString *gravity = child.contentsGravity;
        if (child.contents != nil && ![gravity isEqualToString: kCAGravityResize] &&
            ![gravity isEqualToString: kCAGravityResizeAspect])
            return CGRectInfinite;
    }

    CGRect bounds = values->bounds;
    CGRect frame = CGRectMake(-values->anchorPoint.x * bounds.size.width, -values->anchorPoint.y * bounds.size.height,
                              bounds.size.width, bounds.size.height);
    frame = CGRectApplyAffineTransform(frame, CATransform3DGetAffineTransform(child.transform));
    return CGRectOffset(frame, values->position.x, values->position.y);
}

// The rect a sublayer and its sublayers draw within, in its superlayer's coordinates, looking up to
// depth levels down: CGRectInfinite where contents may draw outside their layer or the tree is deeper.
static CGRect subtreeFrame(CALayer *child, const CALayerFrameValues *values, const CALayerRenderPass *pass,
                           int depth)
{
    NSArray *sublayers = child.sublayers;
    if (child.masksToBounds || [sublayers count] == 0 || [child isKindOfClass: [CATransformLayer class]])
        return drawnFrame(child, values);

    NSString *gravity = child.contentsGravity;
    if (depth == 0 || !hasPlainContents(child) ||
        (child.contents != nil && ![gravity isEqualToString: kCAGravityResize] &&
         ![gravity isEqualToString: kCAGravityResizeAspect]))
        return CGRectInfinite;

    CGRect bounds = values->bounds;
    CGRect extent = CGRectIsEmpty(bounds) ? CGRectNull : bounds;

    // Sublayers are placed by the sublayer transform about the anchor point, as renderLayer does.
    CGFloat anchorX = bounds.origin.x + values->anchorPoint.x * bounds.size.width;
    CGFloat anchorY = bounds.origin.y + values->anchorPoint.y * bounds.size.height;
    CGAffineTransform placed = CGAffineTransformConcat(
            CGAffineTransformConcat(CGAffineTransformMakeTranslation(-anchorX, -anchorY),
                                    CATransform3DGetAffineTransform(child.sublayerTransform)),
            CGAffineTransformMakeTranslation(anchorX, anchorY));
    for (CALayer *sublayer in sublayers) {
        if (sublayer.hidden)
            continue;

        CALayerFrameValues sublayerValues = layerValues(sublayer, pass);
        CGRect frame = subtreeFrame(sublayer, &sublayerValues, pass, depth - 1);
        if (CGRectIsInfinite(frame))
            return CGRectInfinite;
        if (!CGRectIsNull(frame))
            extent = CGRectUnion(extent, CGRectApplyAffineTransform(frame, placed));
    }
    if (CGRectIsNull(extent))
        return CGRectNull;

    // As placeSublayer places the child.
    CGAffineTransform toParent = CGAffineTransformIdentity;
    if (child.geometryFlipped)
        toParent = CGAffineTransformConcat(CGAffineTransformMakeScale(1, -1),
                                           CGAffineTransformMakeTranslation(0, 2 * bounds.origin.y + bounds.size.height));
    toParent = CGAffineTransformConcat(toParent, CGAffineTransformMakeTranslation(-anchorX, -anchorY));
    toParent = CGAffineTransformConcat(toParent, CATransform3DGetAffineTransform(child.transform));
    toParent = CGAffineTransformConcat(toParent, CGAffineTransformMakeTranslation(values->position.x, values->position.y));
    return CGRectApplyAffineTransform(extent, toParent);
}

// The layer's sublayerTransform, about its anchor point.
static CGAffineTransform sublayerTransform(CALayer *layer, const CALayerFrameValues *values) {
    CATransform3D transform = layer.sublayerTransform;
    if (CATransform3DIsIdentity(transform))
        return CGAffineTransformIdentity;

    CGRect bounds = values->bounds;
    CGFloat anchorX = bounds.origin.x + values->anchorPoint.x * bounds.size.width;
    CGFloat anchorY = bounds.origin.y + values->anchorPoint.y * bounds.size.height;
    return CGAffineTransformConcat(
            CGAffineTransformConcat(CGAffineTransformMakeTranslation(-anchorX, -anchorY),
                                    CATransform3DGetAffineTransform(transform)),
            CGAffineTransformMakeTranslation(anchorX, anchorY));
}

static void applySublayerTransform(CALayer *layer, CGContextRef context, const CALayerFrameValues *values) {
    CGAffineTransform transform = sublayerTransform(layer, values);
    if (!CGAffineTransformIsIdentity(transform))
        CGContextConcatCTM(context, transform);
}

static BOOL excluded(CALayer *layer, const CALayerRenderPass *pass) {
    return pass->excludedLayers != nil && [pass->excludedLayers indexOfObjectIdenticalTo: layer] != NSNotFound;
}

// The device rect the sublayer, drawn at alpha with its superlayer's coordinates mapped to the device by
// toDevice, covers with opaque pixels within area: its opaque background, its contents drawn unscaled over
// its bounds if they may be opaque (*check is then set: the caller asks O2ImageIsOpaque only when the rect
// would hide something), or what one of its sublayers covers, looking depth levels down. CGRectNull when
// it hides nothing.
static CGRect opaqueRect(CALayer *child, CGAffineTransform toDevice, CGRect area, const CALayerFrameValues *values,
                         CGFloat alpha, const CALayerRenderPass *pass, int depth, CGImageRef *check)
{
    *check = NULL;
    if (alpha < 1 || values->opacity < 1 || child.hidden || child.mask != nil ||
        child.compositingFilter != nil || [child isKindOfClass: [CATransformLayer class]])
        return CGRectNull;

    CGAffineTransform ctm = CGAffineTransformConcat(sublayerPlacement(child, values), toDevice);
    if (ctm.b != 0 || ctm.c != 0)
        return CGRectNull;
    CGRect onDevice = CGRectApplyAffineTransform(values->bounds, ctm);

    // Edge pixels it covers only in part show what is under them.
    CGFloat minX = ceil(CGRectGetMinX(onDevice)), minY = ceil(CGRectGetMinY(onDevice));
    CGRect inner = CGRectMake(minX, minY, floor(CGRectGetMaxX(onDevice)) - minX, floor(CGRectGetMaxY(onDevice)) - minY);
    CGRect rect = CGRectNull;
    CGColorRef background = child.backgroundColor;
    id contents = child.contents;
    if (background != NULL && CGColorGetAlpha(background) >= 1 && !(child.cornerRadius > 0)) {
        rect = inner;
    } else if (contents != nil && CFGetTypeID((CFTypeRef) contents) == CGImageGetTypeID() && hasPlainContents(child) &&
               CGRectEqualToRect(CGRectStandardize(values->contentsRect), CGRectMake(0, 0, 1, 1)) &&
               [child.contentsGravity isEqualToString: kCAGravityResize]) {
        // As drawContents draws contents within a pixel of their own size: unscaled, on whole pixels.
        CGImageRef image = (CGImageRef) contents;
        CGFloat width = CGImageGetWidth(image), height = CGImageGetHeight(image);
        if (fabs(onDevice.size.width - width) < 1 && fabs(onDevice.size.height - height) < 1) {
            *check = image;
            rect = CGRectMake(round(onDevice.origin.x), round(onDevice.origin.y), width, height);
        }
    }

    // A sublayer, drawn over this layer, hides the same; the largest one counts, and one that hides the
    // whole area ends the search. A layer that masks clips it to its bounds.
    rect = CGRectIntersection(rect, area);
    BOOL masks = child.masksToBounds;
    if (depth > 0 && !CGRectEqualToRect(rect, area) && !(masks && child.cornerRadius > 0)) {
        CGAffineTransform sublayersToDevice = CGAffineTransformConcat(sublayerTransform(child, values), ctm);
        CGFloat best = CGRectIsNull(rect) ? 0 : rect.size.width * rect.size.height;
        for (CALayer *sublayer in child.sublayers) {
            if (excluded(sublayer, pass))
                continue;

            CALayerFrameValues sublayerValues = layerValues(sublayer, pass);
            CGImageRef sublayerCheck;
            CGRect covered = opaqueRect(sublayer, sublayersToDevice, area, &sublayerValues, 1, pass, depth - 1,
                                        &sublayerCheck);
            if (masks)
                covered = CGRectIntersection(covered, inner);
            if (!CGRectIsNull(covered) && covered.size.width * covered.size.height > best) {
                best = covered.size.width * covered.size.height;
                rect = covered;
                *check = sublayerCheck;
                if (CGRectEqualToRect(rect, area))
                    break;
            }
        }
    }
    return rect;
}

typedef struct {
    CGRect rect;
    CGImageRef check;
} CALayerOccluder;

// Whether the device rect drawn, within area, lies in one of the opaque rects.
static BOOL occluded(CGRect drawn, CGRect area, CALayerOccluder *occluders, NSUInteger count) {
    drawn = CGRectIntersection(CGRectIntegral(drawn), area);
    if (CGRectIsNull(drawn) || CGRectIsEmpty(drawn))
        return YES;

    for (NSUInteger i = 0; i < count; i++) {
        if (!CGRectContainsRect(occluders[i].rect, drawn))
            continue;
        if (occluders[i].check != NULL && !O2ImageIsOpaque((O2ImageRef) occluders[i].check)) {
            occluders[i].rect = CGRectNull;
            continue;
        }
        occluders[i].check = NULL;
        return YES;
    }
    return NO;
}

// The blend mode a compositingFilter composites the layer with: a filter name as a string, a CAFilter of
// that type or a CIFilter of the matching Core Image name (CIMultiplyBlendMode). Normal for anything else.
static CGBlendMode compositingBlendMode(id filter) {
    static const struct { NSString *name; CGBlendMode mode; } modes[] = {
        {@"multiplyBlendMode", kCGBlendModeMultiply}, {@"screenBlendMode", kCGBlendModeScreen},
        {@"overlayBlendMode", kCGBlendModeOverlay}, {@"darkenBlendMode", kCGBlendModeDarken},
        {@"lightenBlendMode", kCGBlendModeLighten}, {@"colorDodgeBlendMode", kCGBlendModeColorDodge},
        {@"colorBurnBlendMode", kCGBlendModeColorBurn}, {@"softLightBlendMode", kCGBlendModeSoftLight},
        {@"hardLightBlendMode", kCGBlendModeHardLight}, {@"differenceBlendMode", kCGBlendModeDifference},
        {@"exclusionBlendMode", kCGBlendModeExclusion}, {@"hueBlendMode", kCGBlendModeHue},
        {@"saturationBlendMode", kCGBlendModeSaturation}, {@"colorBlendMode", kCGBlendModeColor},
        {@"luminosityBlendMode", kCGBlendModeLuminosity}, {@"plusD", kCGBlendModePlusDarker},
        {@"plusL", kCGBlendModePlusLighter},
    };
    NSString *name = nil;

    if ([filter isKindOfClass: [NSString class]])
        name = filter;
    else if ([filter isKindOfClass: [CAFilter class]])
        name = [(CAFilter *) filter type];
    else if ([filter respondsToSelector: @selector(name)])
        name = [filter name];
    if (![name isKindOfClass: [NSString class]])
        return kCGBlendModeNormal;

    if ([name hasPrefix: @"CI"] && [name length] > 2)
        name = [[[name substringWithRange: NSMakeRange(2, 1)] lowercaseString]
                stringByAppendingString: [name substringFromIndex: 3]];
    for (size_t i = 0; i < sizeof(modes) / sizeof(modes[0]); i++)
        if ([name isEqualToString: modes[i].name])
            return modes[i].mode;
    return kCGBlendModeNormal;
}

static void renderLayer(CALayer *layer, CGContextRef context, const CALayerFrameValues *values,
                        CGFloat alpha, const CALayerRenderPass *pass)
{
    CGFloat opacity = values->opacity;

    if (layer.hidden || !(opacity > 0) || !(alpha > 0))
        return;

    CGRect bounds = values->bounds;
    // A transform layer draws only its sublayers and does not mask.
    BOOL transformLayer = [layer isKindOfClass: [CATransformLayer class]];
    BOOL masks = layer.masksToBounds && !transformLayer;
    if (masks && !(bounds.size.width > 0 && bounds.size.height > 0))
        return;

    // Copied: drawing code may add or remove sublayers.
    NSArray *children = [layer.sublayers copy];
    // A blend mode applies to the layer as a whole, composited over what is under it.
    CGBlendMode blendMode = compositingBlendMode(layer.compositingFilter);
    BOOL group = (opacity < 1 && layer.allowsGroupOpacity && [children count] > 0) || blendMode != kCGBlendModeNormal;

    CGContextSaveGState(context);
    @try {
        if (masks) {
            CGContextBeginPath(context);
            addRoundedRect(context, layer, bounds, layer.cornerRadius);
            CGContextClip(context);
        }

        if (group) {
            CGContextSetAlpha(context, alpha * opacity);
            CGContextSetBlendMode(context, blendMode);
            CGContextBeginTransparencyLayer(context, NULL);
            alpha = 1;
        } else {
            alpha *= opacity;
            CGContextSetAlpha(context, alpha);
        }

        @try {
            CGRect ownRect = CGContextConvertRectToDeviceSpace(context, bounds);
            CGContextSaveGState(context);
            applySublayerTransform(layer, context, values);

            // Sublayers outside the clip draw nothing. A context without bounds has no box.
            CGRect clip = [children count] != 0 ? CGContextGetClipBoundingBox(context) : CGRectNull;
            if (CGRectEqualToRect(clip, CGRectZero))
                clip = CGRectInfinite;

            // What lies, within the clip, under an opaque sublayer is not drawn: neither the sublayers
            // before it nor this layer's own background and contents.
            NSUInteger count = [children count], occluderCount = 0;
            CALayerOccluder occluders[8];
            NSUInteger occludersAbove[MAX(count, 1)];
            CGRect area = CGRectNull;
            if (count != 0 && !CGRectIsInfinite(clip) && !CGRectIsNull(clip))
                area = CGRectIntegral(CGContextConvertRectToDeviceSpace(context, clip));
            CGAffineTransform toDevice = CGContextGetUserSpaceToDeviceSpaceTransform(context);
            for (NSUInteger i = count; i > 0; i--) {
                occludersAbove[i - 1] = occluderCount;
                CALayer *child = [children objectAtIndex: i - 1];
                if (CGRectIsNull(area) || occluderCount == 8 || excluded(child, pass))
                    continue;

                CALayerFrameValues childValues = layerValues(child, pass);
                CGImageRef check;
                CGRect rect = opaqueRect(child, toDevice, area, &childValues, alpha, pass, 6, &check);
                if (!CGRectIsNull(rect) && !CGRectIsEmpty(rect))
                    occluders[occluderCount++] = (CALayerOccluder){rect, check};
            }

            // Contents placed by a gravity other than resize can draw outside the bounds.
            NSString *gravity = layer.contentsGravity;
            BOOL ownHidden = !CGRectIsNull(area) && occluderCount != 0 &&
                             (masks || [gravity isEqualToString: kCAGravityResize] ||
                              [gravity isEqualToString: kCAGravityResizeAspect]) &&
                             occluded(ownRect, area, occluders, occluderCount);
            if (!transformLayer && !ownHidden) {
                // Drawn without the sublayer transform, which only places sublayers.
                CGContextRestoreGState(context);
                drawBackground(layer, context, bounds);
                drawContents(layer, context, bounds, values->contentsRect);
                CGContextSaveGState(context);
                applySublayerTransform(layer, context, values);
            }

            for (NSUInteger i = 0; i < count; i++) {
                CALayer *child = [children objectAtIndex: i];
                if (excluded(child, pass))
                    continue;

                CALayerFrameValues childValues = layerValues(child, pass);
                CGRect frame = drawnFrame(child, &childValues);
                if (!CGRectIntersectsRect(frame, clip))
                    continue;
                // Occluders are listed from the top, so those above this sublayer come first.
                NSUInteger above = occludersAbove[i];
                if (above != 0) {
                    CGRect extent = subtreeFrame(child, &childValues, pass, 6);
                    if (!CGRectIsInfinite(extent) && !CGRectIsNull(extent) &&
                        occluded(CGContextConvertRectToDeviceSpace(context, extent), area, occluders, above))
                        continue;
                }
                CGContextSaveGState(context);
                placeSublayer(context, child, &childValues);
                renderLayer(child, context, &childValues, alpha, pass);
                CGContextRestoreGState(context);
            }
            CGContextRestoreGState(context);

            // The border covers the sublayers.
            if (!transformLayer)
                drawBorder(layer, context, bounds);
        } @finally {
            if (group)
                CGContextEndTransparencyLayer(context);
        }
    } @finally {
        CGContextRestoreGState(context);
        [children release];
    }
}

static void displayTreeIfNeeded(CALayer *layer) {
    if (layer.hidden)
        return;

    [layer displayIfNeeded];

    NSArray *children = [layer.sublayers copy];
    for (CALayer *child in children)
        displayTreeIfNeeded(child);
    [children release];
}

void CALayerRenderTreeInContext(CALayer *layer, CGContextRef context, CGFloat opacity,
                                const CFTimeInterval *time, NSArray *excludedLayers)
{
    if (layer == nil || context == NULL)
        return;

    CALayerRenderPass pass = {time, excludedLayers};

    [layer retain];
    @try {
        // A prepared tree was laid out and displayed by the caller already, so
        // no delegate draws twice for one frame.
        if (time == NULL) {
            [layer layoutIfNeeded];
            displayTreeIfNeeded(layer);
        }

        CALayerFrameValues values = layerValues(layer, &pass);
        if (!isnan(opacity))
            values.opacity = opacity;
        renderLayer(layer, context, &values, 1, &pass);
    } @finally {
        [layer release];
    }
}

// Where the layer's own background, contents and border draw, in its own coordinates: its bounds, or
// CGRectInfinite for contents of their own extent or placed by a gravity that can leave the bounds.
static CGRect ownExtent(CALayer *layer, const CALayerFrameValues *values) {
    if (!hasPlainContents(layer))
        return CGRectInfinite;

    NSString *gravity = layer.contentsGravity;
    if (!layer.masksToBounds && layer.contents != nil && ![gravity isEqualToString: kCAGravityResize] &&
        ![gravity isEqualToString: kCAGravityResizeAspect])
        return CGRectInfinite;
    return values->bounds;
}

static BOOL collectDamage(CALayer *layer, const CALayerFrameValues *values, CGAffineTransform toRoot, BOOL drawn,
                          BOOL changedAbove, const CALayerRenderPass *pass, CGRect *damage)
{
    BOOL bounded = YES;

    // As renderLayer skips it.
    drawn = drawn && !layer.hidden && values->opacity > 0;
    BOOL masks = layer.masksToBounds && ![layer isKindOfClass: [CATransformLayer class]];
    if (masks && !(values->bounds.size.width > 0 && values->bounds.size.height > 0))
        drawn = NO;

    CGRect rect = CGRectNull;
    if (drawn) {
        rect = ownExtent(layer, values);
        if (!CGRectIsInfinite(rect))
            rect = CGRectApplyAffineTransform(rect, toRoot);
    }

    struct _CALayerComposition *composition = CALayerGetComposition(layer);
    BOOL changed = changedAbove || !composition->valid || composition->changed || CALayerHasAnimations(layer) ||
                   !CGRectEqualToRect(rect, composition->rect) ||
                   !CGAffineTransformEqualToTransform(toRoot, composition->transform);
    if (changed) {
        CGRect old = composition->valid ? composition->rect : CGRectNull;
        if (CGRectIsInfinite(old) || CGRectIsInfinite(rect))
            bounded = NO;
        else
            *damage = CGRectUnion(*damage, CGRectUnion(old, rect));
    }

    composition->rect = rect;
    composition->transform = toRoot;
    composition->valid = YES;
    composition->changed = NO;

    // Placed as renderLayer places them.
    CGAffineTransform inner = CGAffineTransformConcat(sublayerTransform(layer, values), toRoot);
    NSArray *children = [layer.sublayers copy];
    for (CALayer *child in children) {
        CALayerFrameValues childValues = layerValues(child, pass);
        CGAffineTransform childToRoot = CGAffineTransformConcat(sublayerPlacement(child, &childValues), inner);
        bounded = collectDamage(child, &childValues, childToRoot, drawn, changed, pass, damage) && bounded;
    }
    [children release];
    return bounded;
}

BOOL CALayerTreeCollectDamage(CALayer *root, CFTimeInterval time, CGRect *damage) {
    CALayerRenderPass pass = {&time, nil};
    CALayerFrameValues values = layerValues(root, &pass);

    return collectDamage(root, &values, CGAffineTransformIdentity, YES, NO, &pass, damage);
}

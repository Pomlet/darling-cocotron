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
// renderer, contentsCenter stretches the whole part, and parts of contentsRect
// outside the unit square stay empty instead of repeating the edge pixels.

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/NSArray.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CATransformLayer.h>
#import "CALayerInternal.h"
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
    CGContextDrawImage(context, rect, image);
    CGContextRestoreGState(context);

    if (cropped != NULL)
        CGImageRelease(cropped);
}

// Maps the child's coordinates into its superlayer's (after the superlayer's
// sublayerTransform), as CARenderer's matrix does.
static void placeSublayer(CGContextRef context, CALayer *child, const CALayerFrameValues *values) {
    CGRect bounds = values->bounds;

    CGContextTranslateCTM(context, values->position.x, values->position.y);
    CGContextConcatCTM(context, CATransform3DGetAffineTransform(child.transform));
    CGContextTranslateCTM(context,
                          -bounds.origin.x - values->anchorPoint.x * bounds.size.width,
                          -bounds.origin.y - values->anchorPoint.y * bounds.size.height);
    if (child.geometryFlipped) {
        CGContextTranslateCTM(context, 0, 2 * bounds.origin.y + bounds.size.height);
        CGContextScaleCTM(context, 1, -1);
    }
}

// The rect a sublayer draws within, in its superlayer's coordinates: its frame, or CGRectInfinite
// when its sublayers or contents can draw outside it.
static CGRect drawnFrame(CALayer *child, const CALayerFrameValues *values) {
    if (!child.masksToBounds || [child isKindOfClass: [CATransformLayer class]]) {
        if ([child.sublayers count] != 0)
            return CGRectInfinite;

        // Shape layers and layer hosts give contents of their own extent.
        static IMP plainContents;
        if (plainContents == NULL)
            plainContents = [CALayer instanceMethodForSelector: @selector(_contentsForRendering:)];
        if ([child methodForSelector: @selector(_contentsForRendering:)] != plainContents)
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
    BOOL group = opacity < 1 && layer.allowsGroupOpacity && [children count] > 0;

    CGContextSaveGState(context);
    @try {
        if (masks) {
            CGContextBeginPath(context);
            addRoundedRect(context, layer, bounds, layer.cornerRadius);
            CGContextClip(context);
        }

        if (group) {
            CGContextSetAlpha(context, alpha * opacity);
            CGContextBeginTransparencyLayer(context, NULL);
            alpha = 1;
        } else {
            alpha *= opacity;
            CGContextSetAlpha(context, alpha);
        }

        @try {
            if (!transformLayer) {
                drawBackground(layer, context, bounds);
                drawContents(layer, context, bounds, values->contentsRect);
            }

            CGContextSaveGState(context);
            CATransform3D sublayerTransform = layer.sublayerTransform;
            if (!CATransform3DIsIdentity(sublayerTransform)) {
                CGFloat anchorX = bounds.origin.x + values->anchorPoint.x * bounds.size.width;
                CGFloat anchorY = bounds.origin.y + values->anchorPoint.y * bounds.size.height;
                CGContextTranslateCTM(context, anchorX, anchorY);
                CGContextConcatCTM(context, CATransform3DGetAffineTransform(sublayerTransform));
                CGContextTranslateCTM(context, -anchorX, -anchorY);
            }

            // Sublayers outside the clip draw nothing. A context without bounds has no box.
            CGRect clip = [children count] != 0 ? CGContextGetClipBoundingBox(context) : CGRectNull;
            if (CGRectEqualToRect(clip, CGRectZero))
                clip = CGRectInfinite;

            for (CALayer *child in children) {
                if (pass->excludedLayers != nil &&
                    [pass->excludedLayers indexOfObjectIdenticalTo: child] != NSNotFound)
                    continue;

                CALayerFrameValues childValues = layerValues(child, pass);
                if (!CGRectIntersectsRect(drawnFrame(child, &childValues), clip))
                    continue;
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

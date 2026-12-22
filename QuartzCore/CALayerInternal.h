/*
 * This file is part of Darling.
 *
 * Copyright (C) 2022 Darling developers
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

#import <QuartzCore/CALayer.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CARenderer.h>

@class CAArchiveWriter, CAArchiveReader;

@interface CALayer (Internal)
- (CALayerContext *) _context;
- (void) _setContext: (CALayerContext *) context;
- (NSNumber *) _textureId;
- (void) _setTextureId: (NSNumber *) value;
// The contents object last uploaded to the layer's texture.
- (id) _textureContents;
- (void) _setTextureContents: (id) value;
// The seed of the IOSurface contents at their last upload.
- (uint32_t) _textureSeed;
- (void) _setTextureSeed: (uint32_t) value;
// For a layer whose content is not a CGImage (CAMetalLayer draws a texture the
// GPU filled in), draws the content into the current GL context. Called before
// the contents-based path, so a layer with a NULL contents is not skipped.
// Return YES if this drew the layer's content, which suppresses that path: it
// uploads into -_textureId, the very texture such a layer draws from.
- (BOOL) _drawLayerContents: (CGRect) bounds opacity: (CGFloat) opacity;
// What CARenderer draws as the layer's contents, and where. The default is
// -contents across the bounds; *rect comes in as (0, 0, bounds size), in the
// layer's own coordinates. A CALayerHost draws the hosted context's frame
// instead, at that frame's size, where the hosted tree lies.
- (id) _contentsForRendering: (CGRect *) rect;
// YES for a layer whose content is its own state (a path), which a delegate's
// -displayLayer: must not replace.
- (BOOL) _drawsOwnContent;
// -renderInContext: with the given root opacity, leaving
// out the excluded layers and their subtrees, for AppKit, which draws the layers
// of subviews itself. The prepared variant draws the values animations give at
// time, for a tree the caller has laid out and displayed for that frame.
- (void) _darlingRenderInContext: (CGContextRef) context rootOpacity: (CGFloat) opacity;
- (void) _darlingRenderInContext: (CGContextRef) context
                     rootOpacity: (CGFloat) opacity
                 excludingLayers: (NSArray *) excludedLayers;
- (void) _darlingRenderPreparedInContext: (CGContextRef) context atTime: (CFTimeInterval) time;
// Keyed archiving: subclasses call super, then write or read their own keys.
- (void) _encodeAttributes: (CAArchiveWriter *) writer;
- (void) _decodeAttributes: (CAArchiveReader *) reader;
@end

@interface CALayerContext (Internal)
// Draws the part of the tree that lies in rect into the framebuffer bound to
// the current context, one pixel per point, so the framebuffer is rect's size.
// rect is in the coordinates of the root layer's superlayer, where the root's
// position is. With topRowFirst, the picture is drawn upside down, so that
// reading the framebuffer back from row 0 gives its top row first.
- (void) _drawLayerTree: (CALayer *) layer
                 inRect: (CGRect) rect
            topRowFirst: (BOOL) topRowFirst;
// Asks for a frame as -startTimerIfNeeded does, for a change whose layer is flagged
// (_compositionChanged), so only the flagged layers are composed again.
- (void) _requestFrame;
// A layer that left the tree drew in rect, in the root layer's coordinates.
- (void) _layerLeftTreeFromRect: (CGRect) rect;
@end

// What a renderer draws a layer with at a given time: the
// model values, or the ones its running animations give at that time.
typedef struct {
    CGPoint anchorPoint;
    CGPoint position;
    CGRect bounds;
    CGFloat opacity;
    CGRect contentsRect;
} CALayerFrameValues;

// Whether the layer has animations, which renderers sample its values from.
BOOL CALayerHasAnimations(CALayer *layer);
struct _CALayerComposition *CALayerGetComposition(CALayer *layer);

CALayerFrameValues CARendererSampleLayer(CALayer *layer, CFTimeInterval time);
// Where contents of the given size (in points) go in rect for a contentsGravity.
CGRect CARendererContentsRectForGravity(NSString *gravity, CGRect rect, CGSize size);
// The rounded outline of rect for the layer's cornerCurve and maskedCorners.
CGPathRef CARendererCreateRoundedRectPath(CALayer *layer, CGRect rect, CGFloat radius);

// Draws the tree of layer into context, in layer's own
// coordinates (see CALayerRendering.m). An opacity of NAN uses the layer's own.
// A NULL time lays out and displays the tree, then draws the model values.
void CALayerRenderTreeInContext(CALayer *layer, CGContextRef context, CGFloat opacity,
                                const CFTimeInterval *time, NSArray *excludedLayers);

// Measures the tree of root at time: adds to *damage, in root's coordinates, where each layer that
// changed (flagged, animated, new or placed elsewhere, or under such a layer) drew when last measured
// and draws now, and records where each layer draws. Returns NO when the damage has no bounds.
BOOL CALayerTreeCollectDamage(CALayer *root, CFTimeInterval time, CGRect *damage);

@interface CARenderer (Internal)
// Lays out and displays the tree as -render does first, for
// callers that must see every layer's new contents before drawing it.
- (void) _prepareLayerTree;
// Clear to transparent rather than opaque black before drawing, for frames
// that are composited again elsewhere.
- (void) _setClearsToTransparent: (BOOL) value;
// An image drawn over the cleared drawable before the layers, for a drawable that cannot
// blend with what is behind it (nil for none; retained). Fills the drawable.
- (void) _setBackdropImage: (CGImageRef) image;
// The area -render draws the tree into at the given time, in the coordinates
// of the root layer's superlayer (where its position is), or CGRectNull when
// it draws nothing: the frames of the visible layers, with their transforms,
// down to the layers that mask their sublayers to their bounds. Layers are not
// clipped to their superlayer's bounds otherwise. *rootFrame gets the root
// layer's own frame in the same coordinates, even when it is empty.
- (CGRect) _drawnExtentOfLayerTree: (CALayer *) layer
                         rootFrame: (CGRect *) rootFrame
                            atTime: (CFTimeInterval) time;
@end

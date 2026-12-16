/*
 * Copyright (c) 2007 The Khronos Group Inc.
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and /or associated documentation files
 * (the "Materials "), to deal in the Materials without restriction,
 * including without limitation the rights to use, copy, modify, merge,
 * publish, distribute, sublicense, and/or sell copies of the Materials,
 * and to permit persons to whom the Materials are furnished to do so,
 * subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included
 * in all copies or substantial portions of the Materials.
 *
 * THE MATERIALS ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 * EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
 * MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
 * IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
 * DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
 * OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE MATERIALS OR
 * THE USE OR OTHER DEALINGS IN THE MATERIALS.
 */
#import <Onyx2D/O2ClipPhase.h>
#import <Onyx2D/O2ClipState.h>
#import <Onyx2D/O2Color.h>
#import <Onyx2D/O2Context_builtin.h>
#import <Onyx2D/O2Exceptions.h>
#import <Onyx2D/O2GraphicsState.h>
#import <Onyx2D/O2Image.h>
#import <Onyx2D/O2MutablePath.h>
#import <Onyx2D/O2Paint_axialGradient.h>
#import <Onyx2D/O2Paint_conicGradient.h>
#import <Onyx2D/O2Paint_color.h>
#import <Onyx2D/O2Paint_image.h>
#import <Onyx2D/O2Paint_pattern.h>
#import <Onyx2D/O2Paint_radialGradient.h>
#import <Onyx2D/O2Shading.h>
#import <Onyx2D/O2Surface.h>
#import <Onyx2D/VGPath.h>
#if defined(__SSE2__)
#include <emmintrin.h>
#endif

#define MAX_SAMPLES COVERAGE_MULTIPLIER

void O2DContextClipAndFillEdges(O2Context_builtin *self, int fillRuleMask);

// The context's global alpha (CGContextSetAlpha) scales every
// paint except image paints, which apply it themselves. This paint wraps another
// one and multiplies its premultiplied spans by that alpha. Pomlet 29983c97.
@interface O2Paint_globalAlpha : O2Paint {
  @public
    O2Paint *_source;
    O2Float _alpha;
}
- initWithPaint: (O2Paint *) paint alpha: (O2Float) alpha;
@end

@implementation O2Paint_globalAlpha

static int O2ReadGlobalAlpha8u(O2Paint *paint, int x, int y, O2argb8u *span,
                               int length)
{
    O2Paint_globalAlpha *self = (O2Paint_globalAlpha *) paint;
    int count = O2PaintReadSpan_argb8u_PRE(self->_source, x, y, span, length);
    unsigned alpha = (unsigned) floor(self->_alpha * 255 + 0.5);

    for (int i = 0; i < count; i++)
        span[i] = O2argb8uMultiplyByMask8u(span[i], alpha);
    return count;
}

static int O2ReadGlobalAlpha32f(O2Paint *paint, int x, int y, O2argb32f *span,
                                int length)
{
    O2Paint_globalAlpha *self = (O2Paint_globalAlpha *) paint;
    int count = O2PaintReadSpan_largb32f_PRE(self->_source, x, y, span, length);

    for (int i = 0; i < count; i++)
        span[i] = O2argb32fMultiplyByFloat(span[i], self->_alpha);
    return count;
}

- initWithPaint: (O2Paint *) paint alpha: (O2Float) alpha {
    O2PaintInitWithTransform(self, O2AffineTransformIdentity);
    _source = O2PaintRetain(paint);
    _alpha = isfinite(alpha) ? MIN(1, MAX(0, alpha)) : 0;
    _paint_largb8u_PRE = O2ReadGlobalAlpha8u;
    _paint_largb32f_PRE = O2ReadGlobalAlpha32f;
    return self;
}

- (void) dealloc {
    O2PaintRelease(_source);
    [super dealloc];
}

@end

@implementation O2Context_builtin

// The clip realization is recomputed from the phases
// after anything else changed the viewport or the mask.
static void O2ContextInvalidateRealizedClip(O2Context_builtin *self) {
    [self->_realizedClipPhases release];
    self->_realizedClipPhases = nil;
}

static void O2ContextClearSavedClips(O2Context_builtin *self);

+ (BOOL) canInitBitmap {
    return YES;
}

- (void) reallocateForSurface {
    size_t width = O2ImageGetWidth(_surface);

    _damage = O2RectMake(0, 0, width, O2ImageGetHeight(_surface));

    // The rasterizer allocates the winding for the samples it uses.
    free(self->_winding);
    self->_winding = NULL;
    self->_windingLength = 0;
    if (self->_increase != NULL)
        free(self->_increase);
    self->_increase = malloc(width * sizeof(int));
    int i;
    for (i = 0; i < width; i++)
        self->_increase[i] = INT_MAX;
}

- initWithSurface: (O2Surface *) surface flipped: (BOOL) flipped {
    self = [super initWithSurface: surface flipped: flipped];
    if (self == nil)
        return nil;

    _clipMask = nil;

    O2PaintRef paint =
            [[O2Paint_color alloc] initWithGray: 0
                                          alpha: 1
                        surfaceToPaintTransform: O2AffineTransformIdentity];

    O2ContextSetupPaintAndBlendMode(self, paint, kO2BlendModeNormal);

    O2PaintRelease(paint);

    _vpwidth = self->_vpheight = 0;

    _edgeCount = 0;
    _edgeCapacity = 256;
    _edges = NSZoneMalloc(NULL, self->_edgeCapacity * sizeof(Edge *));
    _sortCache =
            NSZoneMalloc(NULL, (self->_edgeCapacity / 2 + 1) * sizeof(Edge *));

    sampleSizeShift = 0;
    numSamples = 0;
    samplesWeight = 0;
    samplesX = NSZoneMalloc(NULL, MAX_SAMPLES * sizeof(O2Float));

    O2RasterizerSetViewport(self, 0, 0, O2ImageGetWidth(_surface),
                            O2ImageGetHeight(_surface));
    [self reallocateForSurface];
    return self;
}

- (void) dealloc {
    O2LayerRelease(_spareLayer);
    O2ClipMaskRelease(_clipMask, _clipMaskBounds);
    [_realizedClipPhases release];
    O2ContextClearSavedClips(self);
    free(_savedClips);
    [_paint release];

    if (_edges != NULL) {
        int i;
        for (i = 0; i < _edgeCount; i++)
            NSZoneFree(NULL, _edges[i]);

        NSZoneFree(NULL, _edges);
    }
    if (_sortCache != NULL)
        NSZoneFree(NULL, _sortCache);

    if (_winding != NULL)
        free(_winding);
    if (_increase != NULL)
        free(_increase);
    if (samplesX != NULL)
        NSZoneFree(NULL, samplesX);

    [super dealloc];
}

- (O2Surface *) surface {
    return _surface;
}

- (void) setWidth: (size_t) width
                          height: (size_t) height
        reallocateOnlyIfRequired: (BOOL) roir
{
    [_surface setWidth: width height: height reallocateOnlyIfRequired: roir];
    [self reallocateForSurface];
    // The viewport is reset below, and a clip mask of
    // the old size would be read out of bounds.
    O2ContextInvalidateRealizedClip(self);
    O2ContextClearSavedClips(self);
    if (_clipMask != nil &&
        (O2ImageGetWidth(_clipMask) != O2ImageGetWidth(_surface) ||
         O2ImageGetHeight(_clipMask) != O2ImageGetHeight(_surface)))
    {
        [_clipMask release];
        _clipMask = nil;
    }
    O2RasterizerSetViewport(self, 0, 0, O2ImageGetWidth(_surface),
                            O2ImageGetHeight(_surface));
    O2AffineTransform flip = {1, 0, 0, -1, 0, O2ImageGetHeight(_surface)};
    O2GStateSetDeviceSpaceCTM(O2ContextCurrentGState(self), flip);
}

- (O2Surface *) createSurfaceWithWidth: (size_t) width height: (size_t) height {
    return [[[self surfaceClass] alloc]
               initWithBytes: NULL
                       width: width
                      height: height
            bitsPerComponent: O2ImageGetBitsPerComponent(_surface)
                 bytesPerRow: 0
                  colorSpace: O2ImageGetColorSpace(_surface)
                  bitmapInfo: O2ImageGetBitmapInfo(_surface)];
}

- (O2Size) size {
    return O2SizeMake(O2ImageGetWidth(_surface), O2ImageGetHeight(_surface));
}

- (O2ContextRef) createCompatibleContextWithSize: (O2Size) size
                                          unused: (NSDictionary *) unused
{
    // No context for an empty or non-finite size, nor
    // when the surface cannot be allocated, instead of a context drawing
    // into no surface. Pomlet fee6a6fd.
    if (!isfinite(size.width) || !isfinite(size.height) ||
        size.width <= 0 || size.height <= 0)
        return NULL;

    O2Surface *surface = [self createSurfaceWithWidth: ceil(size.width)
                                               height: ceil(size.height)];
    if (surface == nil)
        return NULL;

    O2ContextRef result = [[[self class] alloc] initWithSurface: surface
                                                        flipped: NO];
    [surface release];
    return result;
}

// Clears what a transparency layer drew, so it can be reused instead of allocating and clearing a whole surface.
// The layer's damage covers every pixel drawn into it, as its composite already assumes.
static void clearLayerPixels(O2LayerRef layer, O2Rect drawn) {
    O2Surface *surface = O2LayerGetSurface(layer);
    uint8_t *bytes = O2SurfaceGetPixelBytes(surface);
    size_t bytesPerPixel = O2ImageGetBitsPerPixel((O2ImageRef) surface) / 8;
    size_t bytesPerRow = O2ImageGetBytesPerRow(surface);
    int x0 = MAX(0, (int) floor(drawn.origin.x));
    int y0 = MAX(0, (int) floor(drawn.origin.y));
    int x1 = MIN((int) O2ImageGetWidth(surface), (int) ceil(drawn.origin.x + drawn.size.width));
    int y1 = MIN((int) O2ImageGetHeight(surface), (int) ceil(drawn.origin.y + drawn.size.height));

    for (int y = y0; y < y1 && x0 < x1; y++)
        memset(bytes + y * bytesPerRow + x0 * bytesPerPixel, 0, (x1 - x0) * bytesPerPixel);
}

- (void) beginTransparencyLayerWithInfo: (NSDictionary *) unused {
    O2LayerRef layer = _spareLayer;
    O2Surface *spare = layer != NULL ? O2LayerGetSurface(layer) : nil;

    if (spare != nil && O2ImageGetWidth(spare) == ceil([self size].width) &&
        O2ImageGetHeight(spare) == ceil([self size].height))
        _spareLayer = NULL;
    else
        layer = O2LayerCreateWithContext(self, [self size], unused);

    [self->_layerStack addObject: layer];
    // The damage collected until the layer ends is what was drawn into it.
    O2LayerSetOuterDamage(layer, O2ContextBuiltinTakeDamage(self));
    O2LayerRelease(layer);
    O2ContextSaveGState(self);

    /**
     * From Cocoa doc :
     * graphics state parameters remain unchanged except for alpha (which is set
     * to 1), shadow (which is turned off), blend mode (which is set to normal),
     * and other parameters that affect the final composite.
     */
    O2GStateSetBlendMode(O2ContextCurrentGState(self), kO2BlendModeNormal);
    [O2ContextCurrentGState(self) setShadowOffset: O2SizeZero
                                             blur: 0.
                                            color: nil];
    O2GStateSetAlpha(O2ContextCurrentGState(self), 1.);
    // The clip applies once, when the completed layer is composited.
    // Evidence: macOS (Pomlet tests/appkit/ViewOffscreenPixels.m, 29983c97c).
    O2ContextResetClip(self);
}

- (void) endTransparencyLayer {
    O2LayerRef layer = O2LayerRetain([self->_layerStack lastObject]);

    O2ContextRestoreGState(self);
    [self->_layerStack removeLastObject];

    O2Rect drawn = O2ContextBuiltinTakeDamage(self);
    self->_damage = O2LayerGetOuterDamage(layer);

    O2Size size = [self size];

    // The layer holds device pixels: composite it without the current user CTM.
    O2GState *gState = O2ContextCurrentGState(self);
    O2AffineTransform base = O2AffineTransformConcat(
            O2AffineTransformInvert(gState->_userSpaceTransform),
            gState->_deviceSpaceTransform);
    O2ContextSaveGState(self);
    O2GStateSetUserSpaceCTM(O2ContextCurrentGState(self),
                            O2AffineTransformIdentity);
    O2GStateSetDeviceSpaceCTM(O2ContextCurrentGState(self), base);

    if (O2ContextCurrentGState(self)->_shadowKernel) {
        O2Surface *shadow =
                [self createSurfaceWithWidth: O2ImageGetWidth(_surface)
                                      height: O2ImageGetHeight(_surface)];

        O2SurfaceGaussianBlur(shadow, O2LayerGetSurface(layer),
                              O2ContextCurrentGState(self)->_shadowKernel,
                              O2ContextCurrentGState(self)->_shadowColor);
        O2ContextDrawImage(
                self,
                O2RectMake(O2ContextCurrentGState(self)->_shadowOffset.width,
                           O2ContextCurrentGState(self)->_shadowOffset.height,
                           size.width, size.height),
                shadow);
        [shadow release];
    }

    // In the normal blend mode the pixels nothing was drawn into stay as they are, so only the
    // part drawn is composited: the clip is realized first, then the viewport narrowed to that part for the draw.
    // Test: tests/coregraphics/TransparencyLayerDamage.m
    O2GState *composite = O2ContextCurrentGState(self);
    if (composite->_blendMode == kO2BlendModeNormal) {
        if (drawn.size.width > 0 && drawn.size.height > 0) {
            [self clipToState: O2GStateClipState(composite)];
            int vpx = self->_vpx, vpy = self->_vpy, vpwidth = self->_vpwidth, vpheight = self->_vpheight;
            O2Rect narrowed = O2RectIntersection(O2RectMake(vpx, vpy, vpwidth, vpheight), O2RectIntegral(drawn));
            if (narrowed.size.width > 0 && narrowed.size.height > 0) {
                O2RasterizerSetViewport(self, narrowed.origin.x, narrowed.origin.y, narrowed.size.width,
                                        narrowed.size.height);
                O2ContextDrawLayerInRect(self, O2RectMake(0, 0, size.width, size.height), layer);
                O2RasterizerSetViewport(self, vpx, vpy, vpwidth, vpheight);
            }
        }
    } else
        O2ContextDrawLayerInRect(self, O2RectMake(0, 0, size.width, size.height),
                                 layer);
    O2ContextRestoreGState(self);

    O2Surface *surface = O2LayerGetSurface(layer);
    if (surface != nil && O2SurfaceGetPixelBytes(surface) != NULL &&
        O2ImageGetBitsPerPixel((O2ImageRef) surface) % 8 == 0) {
        clearLayerPixels(layer, drawn);
        O2LayerRelease(_spareLayer);
        _spareLayer = layer;
    } else
        O2LayerRelease(layer);
}

void O2ContextDeviceClipReset_builtin(O2Context_builtin *self) {
    O2ContextInvalidateRealizedClip(self);
    O2RasterizerSetViewport(self, 0, 0, O2ImageGetWidth(self->_surface),
                            O2ImageGetHeight(self->_surface));
}

ONYX2D_STATIC void O2ContextClipViewportToPath(O2Context_builtin *self,
                                               O2Path *path)
{
    O2Rect viewport =
            O2RectMake(self->_vpx, self->_vpy, self->_vpwidth, self->_vpheight);
    O2Rect rect = O2PathGetBoundingBox(path);

    rect = O2RectIntegral(rect);

    viewport = O2RectIntersection(viewport, rect);

    self->_vpx = viewport.origin.x;
    self->_vpy = viewport.origin.y;
    self->_vpwidth = viewport.size.width;
    self->_vpheight = viewport.size.height;
}

// A clip that cannot be realized, for want of memory,
// clips everything away rather than letting drawing through unclipped.
// Pomlet b6603e6d.
static void O2ContextClipAway(O2Context_builtin *self) {
    O2RasterizerSetViewport(self, 0, 0, 0, 0);
}

/* Clip masks are as large as the surface, and a view's drawing typically
   makes one in a fresh context, so masks no context uses any more are kept
   here to be reused: clearing the few rows a mask's bounds cover costs much
   less than zeroing a new one. */
#define O2SpareClipMaskCapacity 4

static pthread_mutex_t O2SpareClipMaskLock = PTHREAD_MUTEX_INITIALIZER;
static O2Surface *O2SpareClipMasks[O2SpareClipMaskCapacity];
static O2ClipMaskBounds O2SpareClipMaskBounds[O2SpareClipMaskCapacity];
static unsigned O2SpareClipMaskCount;

/* Releases a clip mask, keeping it for reuse when nothing else holds it. */
static void O2ClipMaskRelease(O2Surface *mask, O2ClipMaskBounds bounds) {
    if (mask == nil)
        return;
    if ([mask retainCount] != 1) {
        [mask release];
        return;
    }

    O2Surface *evicted = nil;

    pthread_mutex_lock(&O2SpareClipMaskLock);
    if (O2SpareClipMaskCount == O2SpareClipMaskCapacity) {
        evicted = O2SpareClipMasks[0];
        O2SpareClipMaskCount--;
        memmove(O2SpareClipMasks, O2SpareClipMasks + 1,
                O2SpareClipMaskCount * sizeof(O2Surface *));
        memmove(O2SpareClipMaskBounds, O2SpareClipMaskBounds + 1,
                O2SpareClipMaskCount * sizeof(O2ClipMaskBounds));
    }
    O2SpareClipMasks[O2SpareClipMaskCount] = mask;
    O2SpareClipMaskBounds[O2SpareClipMaskCount] = bounds;
    O2SpareClipMaskCount++;
    pthread_mutex_unlock(&O2SpareClipMaskLock);
    [evicted release];
}

/* A kept clip mask of the size, cleared, or nil. */
static O2Surface *O2ClipMaskReuse(size_t width, size_t height) {
    O2Surface *mask = nil;
    O2ClipMaskBounds bounds;

    pthread_mutex_lock(&O2SpareClipMaskLock);
    for (unsigned i = O2SpareClipMaskCount; i-- > 0;) {
        if (O2ImageGetWidth(O2SpareClipMasks[i]) != width ||
            O2ImageGetHeight(O2SpareClipMasks[i]) != height)
            continue;

        mask = O2SpareClipMasks[i];
        bounds = O2SpareClipMaskBounds[i];
        O2SpareClipMaskCount--;
        memmove(O2SpareClipMasks + i, O2SpareClipMasks + i + 1,
                (O2SpareClipMaskCount - i) * sizeof(O2Surface *));
        memmove(O2SpareClipMaskBounds + i, O2SpareClipMaskBounds + i + 1,
                (O2SpareClipMaskCount - i) * sizeof(O2ClipMaskBounds));
        break;
    }
    pthread_mutex_unlock(&O2SpareClipMaskLock);
    if (mask == nil)
        return nil;

    uint8_t *bytes = O2SurfaceGetPixelBytes(mask);
    size_t bytesPerRow = O2SurfaceGetBytesPerRow(mask);

    for (long y = bounds.y0; y < bounds.y1; y++)
        memset(bytes + y * bytesPerRow + bounds.x0, 0, bounds.x1 - bounds.x0);
    return mask;
}

static O2Surface *O2ContextCreateClipMask(size_t width, size_t height) {
    O2Surface *reused = O2ClipMaskReuse(width, height);

    if (reused != nil)
        return reused;

    O2ColorSpaceRef gray = O2ColorSpaceCreateDeviceGray();
    O2Surface *mask = [[O2Surface alloc] initWithBytes: NULL
                                                 width: width
                                                height: height
                                      bitsPerComponent: 8
                                           bytesPerRow: 0
                                            colorSpace: gray
                                            bitmapInfo: kO2ImageAlphaNone];

    O2ColorSpaceRelease(gray);
    if (mask != nil && O2SurfaceGetPixelBytes(mask) == NULL) {
        [mask release];
        mask = nil;
    }
    return mask;
}

static BOOL O2ContextSavedClipsShareMask(O2Context_builtin *self,
                                         O2Surface *mask)
{
    for (unsigned i = 0; i < self->_savedClipCount; i++)
        if (self->_savedClips[i].mask == mask)
            return YES;

    return NO;
}

/* The clip mask a new clip of the given box is multiplied into, zero outside
   the box: created open inside it the first time, and copied first while a
   saved clip shares it. Only the mask's bounds, outside which it is zero, are
   written or copied. Returns nil when it cannot be allocated. */
static O2Surface *O2ContextClipMaskForWriting(O2Context_builtin *self, long x0,
                                              long y0, long x1, long y1)
{
    size_t width = O2ImageGetWidth(self->_surface);
    size_t height = O2ImageGetHeight(self->_surface);

    if (width == 0 || height == 0)
        return nil;

    O2ClipMaskBounds old = self->_clipMaskBounds;
    O2ClipMaskBounds box = {x0, y0, MAX(x0, x1), MAX(y0, y1)};

    if (self->_clipMask == nil) {
        old = (O2ClipMaskBounds){0, 0, (long) width, (long) height};
        self->_clipMask = O2ContextCreateClipMask(width, height);
        if (self->_clipMask == nil)
            return nil;

        uint8_t *bytes = O2SurfaceGetPixelBytes(self->_clipMask);
        size_t bytesPerRow = O2SurfaceGetBytesPerRow(self->_clipMask);

        for (long y = box.y0; y < box.y1; y++)
            memset(bytes + y * bytesPerRow + box.x0, 0xFF, box.x1 - box.x0);
        self->_clipMaskBounds = box;
        return self->_clipMask;
    }

    O2ClipMaskBounds kept = {MAX(old.x0, box.x0), MAX(old.y0, box.y0),
                             MIN(old.x1, box.x1), MIN(old.y1, box.y1)};

    if (kept.x1 < kept.x0 || kept.y1 < kept.y0)
        kept = (O2ClipMaskBounds){0, 0, 0, 0};

    uint8_t *from = O2SurfaceGetPixelBytes(self->_clipMask);
    size_t bytesPerRow = O2SurfaceGetBytesPerRow(self->_clipMask);

    if (O2ContextSavedClipsShareMask(self, self->_clipMask)) {
        O2Surface *copy = O2ContextCreateClipMask(width, height);

        if (copy != nil) {
            uint8_t *to = O2SurfaceGetPixelBytes(copy);

            for (long y = kept.y0; y < kept.y1; y++)
                memcpy(to + y * bytesPerRow + kept.x0,
                       from + y * bytesPerRow + kept.x0, kept.x1 - kept.x0);
        }
        O2ClipMaskRelease(self->_clipMask, old);
        self->_clipMask = copy;
    } else {
        for (long y = old.y0; y < old.y1; y++) {
            uint8_t *line = from + y * bytesPerRow;

            if (y < kept.y0 || y >= kept.y1) {
                memset(line + old.x0, 0, old.x1 - old.x0);
            } else {
                memset(line + old.x0, 0, kept.x0 - old.x0);
                memset(line + kept.x1, 0, old.x1 - kept.x1);
            }
        }
    }
    self->_clipMaskBounds = kept;
    return self->_clipMask;
}

static int O2CompareLongs(const void *a, const void *b) {
    long x = *(const long *) a, y = *(const long *) b;

    return (x > y) - (x < y);
}

#define O2DeviceRectsMax 256

// A rectangle of a clip path within the clipped area, with its turn direction.
typedef struct {
    double minX, minY, maxX, maxY;
    int winding;
} O2DeviceRect;

/* Reads a path made only of closed axis-aligned rectangles, such as the
   rectangles a view redraws, into rects clamped to the area. Returns their
   count, and whether every corner is a whole pixel, or 0 for any other path. */
static size_t O2DeviceRectsFromPath(O2Path *path, long x0, long y0, long x1,
                                    long y1, O2DeviceRect *rects, BOOL *whole)
{
    size_t elementCount = O2PathNumberOfElements(path);
    const unsigned char *elements = O2PathElements(path);
    const O2Point *points = O2PathPoints(path);
    size_t count = elementCount / 5;

    if (count == 0 || count * 5 != elementCount ||
        O2PathNumberOfPoints(path) != count * 4 || count > O2DeviceRectsMax)
        return 0;

    *whole = YES;

    for (size_t i = 0; i < count; i++) {
        const unsigned char *e = elements + i * 5;
        const O2Point *p = points + i * 4;

        if (e[0] != kO2PathElementMoveToPoint ||
            e[1] != kO2PathElementAddLineToPoint ||
            e[2] != kO2PathElementAddLineToPoint ||
            e[3] != kO2PathElementAddLineToPoint ||
            e[4] != kO2PathElementCloseSubpath)
            return 0;

        BOOL horizontalFirst = p[0].y == p[1].y && p[1].x == p[2].x &&
                               p[2].y == p[3].y && p[3].x == p[0].x;
        BOOL verticalFirst = p[0].x == p[1].x && p[1].y == p[2].y &&
                             p[2].x == p[3].x && p[3].y == p[0].y;

        if (!horizontalFirst && !verticalFirst)
            return 0;
        for (int j = 0; j < 4; j += 2) {
            if (!(fabs(p[j].x) < 1e7 && fabs(p[j].y) < 1e7))
                return 0;
            if (p[j].x != floor(p[j].x) || p[j].y != floor(p[j].y))
                *whole = NO;
        }

        O2Float turn = (p[1].x - p[0].x) * (p[2].y - p[1].y) -
                       (p[1].y - p[0].y) * (p[2].x - p[1].x);

        rects[i].minX = MAX(x0, MIN(p[0].x, p[2].x));
        rects[i].maxX = MIN(x1, MAX(p[0].x, p[2].x));
        rects[i].minY = MAX(y0, MIN(p[0].y, p[2].y));
        rects[i].maxY = MIN(y1, MAX(p[0].y, p[2].y));
        rects[i].winding = turn > 0 ? 1 : turn < 0 ? -1 : 0;
        if (rects[i].minX >= rects[i].maxX || rects[i].minY >= rects[i].maxY)
            rects[i].winding = 0;
    }

    // Overlapping fractional rectangles would need their union's coverage.
    for (size_t i = 0; !*whole && i < count; i++) {
        for (size_t j = i + 1; rects[i].winding != 0 && j < count; j++) {
            if (rects[j].winding != 0 && rects[i].minX < rects[j].maxX &&
                rects[j].minX < rects[i].maxX && rects[i].minY < rects[j].maxY &&
                rects[j].minY < rects[i].maxY)
                return 0;
        }
    }
    return count;
}

// Whether a pixel with these windings is inside the clip.
static BOOL O2DeviceRectsKeep(int winding, BOOL evenOdd) {
    return evenOdd ? (winding & 1) != 0 : winding != 0;
}

/* Whether whole-pixel rectangles keep every pixel of the area, as one
   rectangle drawn several times over it does, so that they clip nothing the
   area does not. Walks the corners of their union: at each corner that lies
   inside the area, the windings around it must keep the pixel there. */
static BOOL O2DeviceRectsKeepArea(const O2DeviceRect *rects, size_t count,
                                  long x0, long y0, long x1, long y1,
                                  BOOL evenOdd)
{
    long xs[2 * count + 1], ys[2 * count + 1];
    size_t xCount = 0, yCount = 0;

    xs[xCount++] = x0;
    ys[yCount++] = y0;
    for (size_t i = 0; i < count; i++) {
        if (rects[i].winding == 0)
            continue;
        if (rects[i].minX > x0 && rects[i].minX < x1)
            xs[xCount++] = rects[i].minX;
        if (rects[i].maxX > x0 && rects[i].maxX < x1)
            xs[xCount++] = rects[i].maxX;
        if (rects[i].minY > y0 && rects[i].minY < y1)
            ys[yCount++] = rects[i].minY;
        if (rects[i].maxY > y0 && rects[i].maxY < y1)
            ys[yCount++] = rects[i].maxY;
    }

    // Each cell between consecutive edges has one winding; its top left pixel
    // stands for it.
    for (size_t row = 0; row < yCount; row++) {
        for (size_t column = 0; column < xCount; column++) {
            int winding = 0;

            for (size_t i = 0; i < count; i++) {
                if (xs[column] >= rects[i].minX && xs[column] < rects[i].maxX &&
                    ys[row] >= rects[i].minY && ys[row] < rects[i].maxY)
                    winding += rects[i].winding;
            }
            if (!O2DeviceRectsKeep(winding, evenOdd))
                return NO;
        }
    }
    return YES;
}

/* Rectangles from O2DeviceRectsFromPath are applied to the mask row by row
   without rasterizing them. With whole-pixel corners every pixel is covered
   fully or not at all: it stays when the windings of the rectangles over it
   add up to nonzero (odd, with the even-odd rule), and is cleared otherwise.
   Rectangles with fractional corners, as a backing scale leaves them, do not
   overlap; each pixel then keeps the exact share of its area they cover.
   Test: tests/onyx2d-clip-to-rects.m */
static void O2ClipMaskToDeviceRects(uint8_t *bytes, size_t bytesPerRow, long x0,
                                    long y0, long x1, long y1,
                                    const O2DeviceRect *rects, size_t count,
                                    BOOL whole, BOOL evenOdd)
{
    // Rows between two consecutive rectangle edges keep the same pixels, so
    // which ones is worked out once per band of them. A fractional edge gets
    // a band of the one row it crosses.
    long edges[4 * count + 2];
    size_t edgeCount = 0;

    edges[edgeCount++] = y0;
    edges[edgeCount++] = y1;
    for (size_t i = 0; i < count; i++) {
        long rows[] = {floor(rects[i].minY), ceil(rects[i].minY),
                       floor(rects[i].maxY), ceil(rects[i].maxY)};

        for (int j = 0; j < 4; j++) {
            if (rows[j] > y0 && rows[j] < y1)
                edges[edgeCount++] = rows[j];
        }
    }
    qsort(edges, edgeCount, sizeof(long), O2CompareLongs);

    int16_t winding[x1 - x0];
    float cover[x1 - x0];
    uint8_t keep[x1 - x0];

    for (size_t band = 0; band + 1 < edgeCount; band++) {
        long top = edges[band], bottom = edges[band + 1];

        if (top == bottom)
            continue;

        if (whole) {
            memset(winding, 0, sizeof(winding));
            for (size_t i = 0; i < count; i++) {
                if (rects[i].winding == 0 || top < rects[i].minY || top >= rects[i].maxY)
                    continue;
                for (long x = rects[i].minX; x < rects[i].maxX; x++)
                    winding[x - x0] += rects[i].winding;
            }
            for (long x = 0; x < x1 - x0; x++)
                keep[x] = O2DeviceRectsKeep(winding[x], evenOdd) ? 0xFF : 0;
            for (long y = top; y < bottom; y++) {
                uint8_t *line = bytes + y * bytesPerRow + x0;

                for (long x = 0; x < x1 - x0; x++)
                    line[x] &= keep[x];
            }
            continue;
        }

        memset(cover, 0, sizeof(cover));
        for (size_t i = 0; i < count; i++) {
            double rowCover = MIN(top + 1, rects[i].maxY) - MAX(top, rects[i].minY);

            if (rects[i].winding == 0 || rowCover <= 0)
                continue;
            for (long x = floor(rects[i].minX); x < ceil(rects[i].maxX); x++)
                cover[x - x0] += rowCover * (MIN(x + 1, rects[i].maxX) - MAX(x, rects[i].minX));
        }
        for (long x = 0; x < x1 - x0; x++)
            keep[x] = MIN(255, lroundf(cover[x] * 255));
        for (long y = top; y < bottom; y++) {
            uint8_t *line = bytes + y * bytesPerRow + x0;

            for (long x = 0; x < x1 - x0; x++)
                line[x] = (line[x] * (unsigned) keep[x] + 127) / 255;
        }
    }
}

/* Clipping to a path keeps the area the path covers, with the coverage of its
   edge pixels, in the per pixel clip mask that masks and earlier paths also
   use. An axis aligned rectangle only narrows the viewport, as before, so
   the common rectangular clips need no mask. The path is in device space. */
ONYX2D_STATIC BOOL O2ContextClipToPathShape(O2Context_builtin *self,
                                            O2Path *path, BOOL evenOdd)
{
    O2Rect rect;

    O2ContextClipViewportToPath(self, path);
    if (O2PathIsRect(path, &rect))
        return YES;

    size_t width = O2ImageGetWidth(self->_surface);
    size_t height = O2ImageGetHeight(self->_surface);

    // The coverage is rendered only inside the viewport,
    // which now holds the path's bounds intersected with every earlier
    // clip; nothing is drawn outside it. Pomlet 57daa1e9.
    long x0 = MAX(0, (long) self->_vpx);
    long y0 = MAX(0, (long) self->_vpy);
    long x1 = MIN((long) width, (long) self->_vpx + self->_vpwidth);
    long y1 = MIN((long) height, (long) self->_vpy + self->_vpheight);
    long boxWidth = x1 - x0, boxHeight = y1 - y0;

    if (boxWidth <= 0 || boxHeight <= 0)
        return YES;

    O2DeviceRect rects[O2DeviceRectsMax];
    BOOL whole;
    size_t count = O2DeviceRectsFromPath(path, x0, y0, x1, y1, rects, &whole);

    // The viewport already keeps only the area. The check costs the cube of
    // the count, which few rectangles keep small.
    if (count > 0 && count <= 32 && whole &&
        O2DeviceRectsKeepArea(rects, count, x0, y0, x1, y1, evenOdd))
        return YES;

    // Everything outside the area is clipped away.
    O2Surface *mask = O2ContextClipMaskForWriting(self, x0, y0, x1, y1);

    if (mask == nil) {
        O2ContextClipAway(self);
        return NO;
    }

    uint8_t *bytes = O2SurfaceGetPixelBytes(mask);
    size_t bytesPerRow = O2SurfaceGetBytesPerRow(mask);

    if (count > 0) {
        O2ClipMaskToDeviceRects(bytes, bytesPerRow, x0, y0, x1, y1, rects,
                                count, whole, evenOdd);
        return YES;
    }

    // Coverage of the path, rendered white on black by the context's own
    // anti-aliasing rasterizer into a surface of the area's size, which
    // O2Surface allocates zeroed (Pomlet 88ecffe3).
    O2ColorSpaceRef gray = O2ColorSpaceCreateDeviceGray();
    O2Surface *coverage = [[O2Surface alloc] initWithBytes: NULL
                                                     width: boxWidth
                                                    height: boxHeight
                                          bitsPerComponent: 8
                                               bytesPerRow: 0
                                                colorSpace: gray
                                                bitmapInfo: kO2ImageAlphaNone];

    O2ColorSpaceRelease(gray);

    // The path is in device space, which is what the coverage surface is in as
    // well: its context must not flip it a second time.
    O2Context_builtin *context = nil;

    if (coverage != nil && O2SurfaceGetPixelBytes(coverage) != NULL)
        context = [[[self class] alloc] initWithSurface: coverage flipped: YES];
    if (context == nil) {
        [coverage release];
        O2ContextClipAway(self);
        return NO;
    }

    O2MutablePathRef moved = O2PathCreateMutableCopy(path);

    // The clip edge is anti-aliased only when the
    // clipping context is, at its quality, as a fill there would be.
    // Pomlet c8f835bb.
    O2GState *state = O2ContextCurrentGState(self);
    O2GState *coverageState = O2ContextCurrentGState(context);

    [coverageState setShouldAntialias: state->_shouldAntialias];
    coverageState->_antialiasingQuality = state->_antialiasingQuality;

    O2PathApplyTransform(moved, O2AffineTransformMakeTranslation(-x0, -y0));
    O2ContextAddPath(context, moved);
    O2ContextSetGrayFillColor(context, 1, 1);
    if (evenOdd)
        O2ContextEOFillPath(context);
    else
        O2ContextFillPath(context);
    O2PathRelease(moved);

    uint8_t *source = O2SurfaceGetPixelBytes(coverage);
    size_t sourceBytesPerRow = O2SurfaceGetBytesPerRow(coverage);

    // The flipped coverage context keeps device row y in its row y.
    // Test: tests/onyx2d-clip-to-rects.m
    for (long y = 0; y < boxHeight; y++) {
        uint8_t *line = bytes + (y0 + y) * bytesPerRow + x0;
        uint8_t *from = source + y * sourceBytesPerRow;

        for (long x = 0; x < boxWidth; x++)
            line[x] = (line[x] * (unsigned) from[x] + 127) / 255;
    }
    O2ContextRelease(context);
    [coverage release];
    return YES;
}

void O2ContextDeviceClipToNonZeroPath_builtin(O2Context_builtin *self,
                                              O2Path *path)
{
    O2ContextInvalidateRealizedClip(self);
    O2ContextClipToPathShape(self, path, NO);
}

void O2ContextDeviceClipToEvenOddPath_builtin(O2Context_builtin *self,
                                              O2Path *path)
{
    O2ContextInvalidateRealizedClip(self);
    O2ContextClipToPathShape(self, path, YES);
}

static BOOL O2ContextDeviceClipToMask_builtin(O2Context_builtin *self,
                                              O2ClipPhase *phase);

static O2ClipRealization O2ContextClipRealization(O2Context_builtin *self,
                                                  O2GState *gState)
{
    O2ClipRealization result = {
        O2ImageGetWidth(self->_surface), O2ImageGetHeight(self->_surface),
        gState->_shouldAntialias, gState->_antialiasingQuality,
        gState->_interpolationQuality};

    return result;
}

static BOOL O2ClipRealizationEqual(O2ClipRealization a, O2ClipRealization b) {
    return a.width == b.width && a.height == b.height &&
           a.shouldAntialias == b.shouldAntialias &&
           a.antialiasingQuality == b.antialiasingQuality &&
           a.interpolationQuality == b.interpolationQuality;
}

// A rectangle only narrows the viewport; other phases write the mask.
static BOOL O2ClipPhaseIsRect(O2ClipPhase *phase) {
    int type = O2ClipPhasePhaseType(phase);
    O2Rect rect;

    return (type == O2ClipPhaseNonZeroPath || type == O2ClipPhaseEOPath) &&
           O2PathIsRect(O2ClipPhaseObject(phase), &rect);
}

static BOOL O2ClipPhasesAreRects(NSArray *phases, NSUInteger start) {
    for (NSUInteger i = start; i < [phases count]; i++)
        if (!O2ClipPhaseIsRect([phases objectAtIndex: i]))
            return NO;

    return YES;
}

static BOOL O2ContextApplyClipPhase(O2Context_builtin *self,
                                    O2ClipPhase *phase)
{
    switch (O2ClipPhasePhaseType(phase)) {

    case O2ClipPhaseNonZeroPath:
        return O2ContextClipToPathShape(self, O2ClipPhaseObject(phase), NO);

    case O2ClipPhaseEOPath:
        return O2ContextClipToPathShape(self, O2ClipPhaseObject(phase), YES);

    case O2ClipPhaseMask:
        return O2ContextDeviceClipToMask_builtin(self, phase);
    }
    return YES;
}

// The viewport the first count phases leave; masks do not narrow it.
static void O2ContextClipViewportToPhases(O2Context_builtin *self,
                                          NSArray *phases, NSUInteger count)
{
    O2RasterizerSetViewport(self, 0, 0, O2ImageGetWidth(self->_surface),
                            O2ImageGetHeight(self->_surface));
    for (NSUInteger i = 0; i < count; i++) {
        O2ClipPhase *phase = [phases objectAtIndex: i];
        int type = O2ClipPhasePhaseType(phase);

        if (type == O2ClipPhaseNonZeroPath || type == O2ClipPhaseEOPath)
            O2ContextClipViewportToPath(self, O2ClipPhaseObject(phase));
    }
}

/* Views clip again to new phase objects for the same
   shapes, so phases also match when they clip to equal paths, or to the
   same unchangeable mask image in the same place. Pomlet 402c4d4b. */
static BOOL O2ClipPhasesEquivalent(O2ClipPhase *a, O2ClipPhase *b) {
    if (a == b)
        return YES;

    int type = O2ClipPhasePhaseType(a);
    id object = O2ClipPhaseObject(a), other = O2ClipPhaseObject(b);

    if (type != O2ClipPhasePhaseType(b))
        return NO;
    if (type == O2ClipPhaseNonZeroPath || type == O2ClipPhaseEOPath)
        return object == other ||
               (object != nil && other != nil && O2PathEqualToPath(object, other));
    if (type != O2ClipPhaseMask || object != other ||
        !O2SurfaceImageIsImmutableSnapshot(object))
        return NO;

    O2Rect r = O2ClipPhaseRect(a), q = O2ClipPhaseRect(b);
    O2AffineTransform s = O2ClipPhaseTransform(a), t = O2ClipPhaseTransform(b);

    return r.origin.x == q.origin.x && r.origin.y == q.origin.y &&
           r.size.width == q.size.width && r.size.height == q.size.height &&
           s.a == t.a && s.b == t.b && s.c == t.c && s.d == t.d &&
           s.tx == t.tx && s.ty == t.ty;
}

static NSUInteger O2ClipPhasesCommonPrefix(NSArray *a, NSArray *b) {
    NSUInteger count = MIN([a count], [b count]), i;

    for (i = 0; i < count; i++)
        if (!O2ClipPhasesEquivalent([a objectAtIndex: i], [b objectAtIndex: i]))
            break;

    return i;
}

/* Realized clips with a mask are kept, newest last, so
   that restoring an ancestor of a masked clip, or clipping a sibling under
   it, does not rasterize the ancestor's paths and masks again. Masks are
   only read once saved; a clip written into a saved mask writes a copy.
   Bounded by count and by mask memory. Pomlet 615e70e9. */
enum {
    O2SavedClipCapacity = 16,
    O2SavedClipBytes = 64 * 1024 * 1024
};

static void O2SavedClipRelease(O2SavedClip *saved) {
    [saved->phases release];
    O2ClipMaskRelease(saved->mask, saved->maskBounds);
}

static void O2ContextRemoveSavedClip(O2Context_builtin *self, unsigned index) {
    O2SavedClipRelease(&self->_savedClips[index]);
    self->_savedClipCount--;
    memmove(self->_savedClips + index, self->_savedClips + index + 1,
            (self->_savedClipCount - index) * sizeof(O2SavedClip));
}

static void O2ContextClearSavedClips(O2Context_builtin *self) {
    while (self->_savedClipCount > 0)
        O2ContextRemoveSavedClip(self, self->_savedClipCount - 1);
}

static void O2ContextSaveRealizedClip(O2Context_builtin *self) {
    if (self->_realizedClipPhases == nil || self->_clipMask == nil)
        return;

    for (unsigned i = 0; i < self->_savedClipCount; i++) {
        O2SavedClip *saved = &self->_savedClips[i];

        if (saved->mask == self->_clipMask && saved->vpx == self->_vpx &&
            saved->vpy == self->_vpy && saved->vpwidth == self->_vpwidth &&
            saved->vpheight == self->_vpheight &&
            [saved->phases count] == [self->_realizedClipPhases count])
            return;
    }

    size_t maskBytes = O2SurfaceGetBytesPerRow(self->_clipMask) *
                       O2ImageGetHeight(self->_clipMask);
    unsigned limit = maskBytes > O2SavedClipBytes
            ? 0 : MIN(O2SavedClipCapacity, O2SavedClipBytes / MAX(maskBytes, 1));

    if (limit == 0)
        return;
    if (self->_savedClips == NULL) {
        self->_savedClips = malloc(O2SavedClipCapacity * sizeof(O2SavedClip));
        if (self->_savedClips == NULL)
            return;
    }
    while (self->_savedClipCount >= limit)
        O2ContextRemoveSavedClip(self, 0);

    O2SavedClip *saved = &self->_savedClips[self->_savedClipCount++];

    saved->phases = [self->_realizedClipPhases retain];
    saved->mask = [self->_clipMask retain];
    saved->maskBounds = self->_clipMaskBounds;
    saved->vpx = self->_vpx;
    saved->vpy = self->_vpy;
    saved->vpwidth = self->_vpwidth;
    saved->vpheight = self->_vpheight;
    saved->realization = self->_realizedClip;
}

/* Restores the saved clip that has the most phases in common with phases,
   provided the phases it has beyond those are rectangles, if that is more
   than minimum. Returns how many phases it realized, or 0. */
static NSUInteger O2ContextRestoreSavedClip(O2Context_builtin *self,
                                            NSArray *phases,
                                            O2ClipRealization realization,
                                            NSUInteger minimum)
{
    unsigned best = 0;
    NSUInteger bestCommon = minimum;

    for (unsigned i = 0; i < self->_savedClipCount; i++) {
        O2SavedClip *saved = &self->_savedClips[i];

        if (!O2ClipRealizationEqual(saved->realization, realization))
            continue;

        NSUInteger common = O2ClipPhasesCommonPrefix(saved->phases, phases);

        if (common > bestCommon && O2ClipPhasesAreRects(saved->phases, common)) {
            best = i;
            bestCommon = common;
        }
    }
    if (bestCommon == minimum)
        return 0;

    O2SavedClip found = self->_savedClips[best];

    // Most recently used last.
    memmove(self->_savedClips + best, self->_savedClips + best + 1,
            (self->_savedClipCount - best - 1) * sizeof(O2SavedClip));
    self->_savedClips[self->_savedClipCount - 1] = found;

    [found.mask retain];
    O2ClipMaskRelease(self->_clipMask, self->_clipMaskBounds);
    self->_clipMask = found.mask;
    self->_clipMaskBounds = found.maskBounds;
    if (bestCommon == [found.phases count])
        O2RasterizerSetViewport(self, found.vpx, found.vpy, found.vpwidth,
                                found.vpheight);
    else
        O2ContextClipViewportToPhases(self, phases, bestCommon);
    return bestCommon;
}

/* Realizing a clip rasterizes every curved path and
   resamples every mask of it, and restoring a graphics state realizes the
   restored clip again. Phases are shared between a state and the states
   saved from it, so the clip realized last is reused for the phases it has
   in common with the new clip, as long as the phases it has beyond those
   are rectangles, which only narrowed the viewport: restoring a state, or
   clipping a sibling view to another rectangle, then touches no mask, and
   adding clips applies only the added phases. Clips realized with a mask
   are also kept to restore from. Pomlet 8959e389, 7e901005, 615e70e9. */
- (void) clipToState: (O2ClipState *) clipState {
    O2GState *gState = O2ContextCurrentGState(self);
    NSArray *phases = [O2GStateClipState(gState) clipPhases];
    NSUInteger count = [phases count], start = 0;
    O2ClipRealization realization = O2ContextClipRealization(self, gState);

    if (_realizedClipPhases != nil &&
        O2ClipRealizationEqual(_realizedClip, realization))
    {
        NSUInteger realizedCount = [_realizedClipPhases count];
        NSUInteger common = O2ClipPhasesCommonPrefix(_realizedClipPhases, phases);

        if (common == realizedCount && common == count)
            return;
        if (O2ClipPhasesAreRects(_realizedClipPhases, common))
            start = common;
    }

    O2ContextSaveRealizedClip(self);

    NSUInteger restored =
            O2ContextRestoreSavedClip(self, phases, realization, start);

    if (restored > 0)
        start = restored;
    else if (start > 0 && start < [_realizedClipPhases count])
        O2ContextClipViewportToPhases(self, phases, start);

    if (start == 0) {
        O2ContextDeviceClipReset_builtin(self);
        O2ClipMaskRelease(_clipMask, _clipMaskBounds);
        _clipMask = nil;
    }

    BOOL realized = YES;

    for (NSUInteger i = start; i < count; i++)
        if (!O2ContextApplyClipPhase(self, [phases objectAtIndex: i]))
            realized = NO;

    [_realizedClipPhases release];
    if (!realized)
        _realizedClipPhases = nil;
    else if (phases != nil)
        _realizedClipPhases = [phases copy];
    else
        _realizedClipPhases = [[NSArray alloc] init];
    _realizedClip = realization;
}

ONYX2D_STATIC O2Paint *paintFromColor(O2Context_builtin *self, O2ColorRef color,
                                      O2AffineTransform surfaceToPaintMatrix)
{
    O2Paint *result = nil;
    O2PatternRef pattern = O2ColorGetPattern(color);

    // A color of a profiled space is converted to the space of the surface.
    O2ColorRef converted = NULL;
    if (pattern == NULL) {
        O2ColorSpaceRef surfaceSpace = O2ImageGetColorSpace(self->_surface);
        O2ColorSpaceRef colorSpace = O2ColorGetColorSpace(color);
        O2ColorProfile surfaceProfile, colorProfile;
        CFStringRef surfaceName = O2ColorSpaceGetName(surfaceSpace);
        CFStringRef colorName = O2ColorSpaceGetName(colorSpace);
        if (surfaceName != NULL && colorName != NULL &&
            !CFEqual(surfaceName, colorName) &&
            O2ColorSpaceGetColorProfile(surfaceSpace, &surfaceProfile) &&
            O2ColorSpaceGetColorProfile(colorSpace, &colorProfile)) {
            converted = O2ColorCreateCopyByMatchingToColorSpace(surfaceSpace,
                                                                color);
            if (converted != NULL)
                color = converted;
        }
    }

    if (pattern != NULL) {
        O2GState *gState = O2ContextCurrentGState(self);
        O2Size size = [pattern bounds].size;
        O2Surface *surface = [self createSurfaceWithWidth: size.width
                                                   height: size.height];
        O2BitmapContext *context =
                [[[self class] alloc] initWithSurface: surface flipped: NO];

        O2ContextClearRect(context, O2RectMake(0, 0, size.width, size.height));
        // do save/restore? probably pointless
        [pattern drawInContext: context];

        // The pattern color's alpha applies to the tile, and an
        // uncolored (stencil) pattern is painted in the components of the color, read
        // through the pattern space's base space. Pomlet dcb24f71.
        O2Float rgb[4] = {0, 0, 0, 1};
        BOOL stencil = !O2PatternIsColored(pattern);
        if (stencil) {
            O2ColorSpaceRef base =
                    O2ColorSpaceGetBaseColorSpace(O2ColorGetColorSpace(color));
            if (base == NULL || !O2ColorConvertComponentsToDeviceRGB(
                                        base, O2ColorGetComponents(color), rgb))
                NSLog(@"Unsupported pattern base color space; using black tint");
        }

        result = [[O2Paint_pattern alloc]
                          initWithImage: surface
                surfaceToPaintTransform: surfaceToPaintMatrix
                                  phase: O2GStatePatternPhase(gState)
                                  alpha: O2ColorGetAlpha(color)
                                   tint: stencil ? rgb : NULL];

        O2ContextRelease(context);
        [surface release];
    } else {
        size_t count = O2ColorGetNumberOfComponents(color);
        const O2Float *components = O2ColorGetComponents(color);

        if (count == 2)
            result = [[O2Paint_color alloc] initWithGray: components[0]
                                                   alpha: components[1]
                                 surfaceToPaintTransform: surfaceToPaintMatrix];
        else if (count == 4)
            result = [[O2Paint_color alloc] initWithRed: components[0]
                                                  green: components[1]
                                                   blue: components[2]
                                                  alpha: components[3]
                                surfaceToPaintTransform: surfaceToPaintMatrix];
        else
            result = [[O2Paint_color alloc] initWithGray: 0
                                                   alpha: 1
                                 surfaceToPaintTransform: surfaceToPaintMatrix];
    }

    O2ColorRelease(converted);
    return result;
}

/* Premultiplied source over, each channel s + d * (1 - a), of a row of
   pixels in the surface's order; RGBA sources are swapped first. */
static inline uint32_t sourceOverPixel(uint32_t pixel, uint32_t under) {
    uint32_t keep = 255 - (pixel >> 24);
    uint32_t rb = (under & 0x00FF00FF) * keep + 0x00800080;
    rb = ((rb + ((rb >> 8) & 0x00FF00FF)) >> 8) & 0x00FF00FF;
    uint32_t ag = ((under >> 8) & 0x00FF00FF) * keep + 0x00800080;
    ag = (ag + ((ag >> 8) & 0x00FF00FF)) & 0xFF00FF00;
    return pixel + rb + ag;
}

/* A premultiplied pixel at alpha / 255 of its opacity, rounded as sourceOverPixel scales the pixel under. */
static inline uint32_t scalePixel(uint32_t pixel, uint32_t alpha) {
    uint32_t rb = (pixel & 0x00FF00FF) * alpha + 0x00800080;
    rb = ((rb + ((rb >> 8) & 0x00FF00FF)) >> 8) & 0x00FF00FF;
    uint32_t ag = ((pixel >> 8) & 0x00FF00FF) * alpha + 0x00800080;
    ag = (ag + ((ag >> 8) & 0x00FF00FF)) & 0xFF00FF00;
    return rb | ag;
}

static inline uint32_t swapRedBlue(uint32_t pixel) {
    return (pixel & 0xFF00FF00) | ((pixel & 0xFF) << 16) | ((pixel >> 16) & 0xFF);
}

/* Pixels blended source over, each made opaque first if makeOpaque and scaled by alpha / 255. */
static void sourceOverRow(uint32_t *to, const uint32_t *from, int count, BOOL swap, BOOL makeOpaque, uint32_t alpha) {
    int i = 0;
#if defined(__SSE2__)
    // Four pixels at a time, with the same arithmetic as sourceOverPixel; window layers are
    // composited this way on every frame. Test: tests/onyx2d-image-pixel-blend-wide.c
    const __m128i zero = _mm_setzero_si128();
    const __m128i opaque = _mm_set1_epi32((int) 0xFF000000);
    const __m128i half = _mm_set1_epi16(0x80);
    const __m128i ag = _mm_set1_epi32((int) 0xFF00FF00);
    const __m128i low = _mm_set1_epi32(0xFF);
    const __m128i scale = _mm_set1_epi16((short) alpha);
    for (; i + 4 <= count; i += 4) {
        __m128i s = _mm_loadu_si128((const __m128i *) (from + i));
        if (swap)
            s = _mm_or_si128(_mm_and_si128(s, ag),
                             _mm_or_si128(_mm_slli_epi32(_mm_and_si128(s, low), 16),
                                          _mm_and_si128(_mm_srli_epi32(s, 16), low)));
        if (makeOpaque)
            s = _mm_or_si128(s, opaque);
        if (alpha != 255) {
            __m128i lo = _mm_add_epi16(_mm_mullo_epi16(_mm_unpacklo_epi8(s, zero), scale), half);
            __m128i hi = _mm_add_epi16(_mm_mullo_epi16(_mm_unpackhi_epi8(s, zero), scale), half);
            lo = _mm_srli_epi16(_mm_add_epi16(lo, _mm_srli_epi16(lo, 8)), 8);
            hi = _mm_srli_epi16(_mm_add_epi16(hi, _mm_srli_epi16(hi, 8)), 8);
            s = _mm_packus_epi16(lo, hi);
        }
        if (_mm_movemask_epi8(_mm_cmpeq_epi32(s, zero)) == 0xFFFF)
            continue;
        if (_mm_movemask_epi8(_mm_cmpeq_epi32(_mm_and_si128(s, opaque), opaque)) == 0xFFFF) {
            _mm_storeu_si128((__m128i *) (to + i), s);
            continue;
        }
        __m128i d = _mm_loadu_si128((const __m128i *) (to + i));
        __m128i keep = _mm_sub_epi32(low, _mm_srli_epi32(s, 24));
        keep = _mm_or_si128(keep, _mm_slli_epi32(keep, 16));
        __m128i lo = _mm_add_epi16(_mm_mullo_epi16(_mm_unpacklo_epi8(d, zero), _mm_unpacklo_epi32(keep, keep)), half);
        __m128i hi = _mm_add_epi16(_mm_mullo_epi16(_mm_unpackhi_epi8(d, zero), _mm_unpackhi_epi32(keep, keep)), half);
        lo = _mm_srli_epi16(_mm_add_epi16(lo, _mm_srli_epi16(lo, 8)), 8);
        hi = _mm_srli_epi16(_mm_add_epi16(hi, _mm_srli_epi16(hi, 8)), 8);
        _mm_storeu_si128((__m128i *) (to + i), _mm_add_epi32(s, _mm_packus_epi16(lo, hi)));
    }
#endif
    for (; i < count; i++) {
        uint32_t pixel = swap ? swapRedBlue(from[i]) : from[i];
        if (makeOpaque)
            pixel |= 0xFF000000;
        if (alpha != 255)
            pixel = scalePixel(pixel, alpha);
        if (pixel >> 24 == 255)
            to[i] = pixel;
        else if (pixel != 0)
            to[i] = sourceOverPixel(pixel, to[i]);
    }
}

/* One row of an image written over the surface: copied, or blended source
   over. One plain loop per case, so the compiler can vectorize them. */
static void writeImageRow(uint32_t *to, const uint32_t *from, int count,
                          BOOL swap, BOOL opaque, BOOL blend)
{
    if (!swap && !opaque && !blend)
        memcpy(to, from, count * 4);
    else if (!swap && opaque)
        for (int i = 0; i < count; i++)
            to[i] = from[i] | 0xFF000000;
    else if (opaque)
        for (int i = 0; i < count; i++)
            to[i] = swapRedBlue(from[i]) | 0xFF000000;
    else if (!blend)
        for (int i = 0; i < count; i++)
            to[i] = swapRedBlue(from[i]);
    else
        sourceOverRow(to, from, count, swap, NO, 255);
}

/* under + (over - under) * coverage, each channel. */
static inline uint32_t mixPixels(uint32_t under, uint32_t over,
                                 uint32_t coverage)
{
    uint32_t keep = 255 - coverage;
    uint32_t result = 0;

    for (int shift = 0; shift < 32; shift += 8) {
        uint32_t u = (under >> shift) & 0xFF, o = (over >> shift) & 0xFF;
        result |= ((u * keep + o * coverage + 127) / 255) << shift;
    }
    return result;
}

/* Writes count pixels of a row through write, within the clip's coverage of
   them (NULL: all covered). Runs the clip covers fully or not at all are
   written or skipped whole; pixels on its antialiased edge move toward the
   result by their coverage. */
typedef void (*O2PixelRowWriter)(uint32_t *to, int offset, int count,
                                 const void *info);

static void writeClippedRow(uint32_t *to, int count, const uint8_t *coverage,
                            O2PixelRowWriter write, const void *info)
{
    if (coverage == NULL) {
        write(to, 0, count, info);
        return;
    }

    for (int i = 0; i < count;) {
        uint8_t value = coverage[i];
        int end = i + 1;

        if (value == 0 || value == 255) {
            // Eight bytes at a time across the long runs a rectangular clip leaves.
            uint64_t run = value == 0 ? 0 : UINT64_MAX;
            uint64_t next;

            while (end + 8 <= count &&
                   (memcpy(&next, coverage + end, 8), next == run))
                end += 8;
            while (end < count && coverage[end] == value)
                end++;
            if (value == 255)
                write(to + i, i, end - i, info);
        } else {
            uint32_t under = to[i];
            write(to + i, i, 1, info);
            to[i] = mixPixels(under, to[i], value);
        }
        i = end;
    }
}

/* The clip mask's coverage of row y from x on, or NULL when there is no
   mask. */
static const uint8_t *clipCoverage(O2Context_builtin *self, int x, int y) {
    O2Surface *mask = self->_clipMask;

    if (mask == nil)
        return NULL;
    return (const uint8_t *) O2SurfaceGetPixelBytes(mask) +
           y * O2ImageGetBytesPerRow(mask) + x;
}

/* Whether the clip mask, if any, covers the surface's pixels x0..x1, y0..y1. */
static BOOL clipCoverageAvailable(O2Context_builtin *self, int x1, int y1) {
    O2Surface *mask = self->_clipMask;

    return mask == nil || (O2SurfaceGetPixelBytes(mask) != NULL &&
                           (int) O2ImageGetWidth(mask) >= x1 &&
                           (int) O2ImageGetHeight(mask) >= y1);
}

/* Whether the surface holds 32-bit little-endian premultiplied ARGB pixels,
   which the pixel-for-pixel paths write directly. */
static BOOL surfaceIsDirectARGB(O2Surface *surface) {
    O2BitmapInfo info = O2ImageGetBitmapInfo(surface);
    O2BitmapInfo alpha = info & kO2BitmapAlphaInfoMask;

    return O2ImageGetBitsPerPixel(surface) == 32 &&
           (info & kO2BitmapByteOrderMask) == kO2BitmapByteOrder32Little &&
           (alpha == kO2ImageAlphaPremultipliedFirst ||
            alpha == kO2ImageAlphaNoneSkipFirst) &&
           O2SurfaceGetPixelBytes(surface) != NULL;
}

typedef struct {
    const uint32_t *from;
    BOOL swap, opaque, blend;
    // The context's alpha, 0 to 255; below 255 the image is scaled by it and blended.
    uint32_t alpha;
} O2ImageRowInfo;

static void writeImageRowRun(uint32_t *to, int offset, int count,
                             const void *info)
{
    const O2ImageRowInfo *row = info;
    const uint32_t *from = row->from + offset;

    if (row->alpha == 255)
        writeImageRow(to, from, count, row->swap, row->opaque, row->blend);
    else
        sourceOverRow(to, from, count, row->swap, row->opaque, row->alpha);
}

/* A solid color filling a rectangle whose edges fall on pixel boundaries,
   as backgrounds and cleared areas do, covers whole pixels: they are written
   directly instead of rasterized. */
typedef struct {
    uint32_t color;
} O2FillRowInfo;

static void writeColorRun(uint32_t *to, int offset, int count,
                          const void *info)
{
    uint32_t color = ((const O2FillRowInfo *) info)->color;

    for (int i = 0; i < count; i++)
        to[i] = color;
}

static void writeColorOverRun(uint32_t *to, int offset, int count,
                              const void *info)
{
    uint32_t color = ((const O2FillRowInfo *) info)->color;

    for (int i = 0; i < count; i++)
        to[i] = sourceOverPixel(color, to[i]);
}

static BOOL fillRectPixelForPixel(O2Context_builtin *self, O2GState *gState,
                                  O2Paint *paint, O2AffineTransform m)
{
    O2Surface *surface = self->_surface;
    const O2Float epsilon = 1.0e-4;
    O2Rect rect;

    if ([self->_layerStack count] > 0 || gState->_alpha != 1 ||
        (gState->_blendMode != kO2BlendModeNormal &&
         gState->_blendMode != kO2BlendModeCopy) ||
        ![paint isMemberOfClass: [O2Paint_color class]] || m.b != 0 ||
        m.c != 0 || !O2PathIsRect(self->_path, &rect) ||
        !surfaceIsDirectARGB(surface))
        return NO;

    O2Float xa = m.a * rect.origin.x + m.tx;
    O2Float xb = m.a * (rect.origin.x + rect.size.width) + m.tx;
    O2Float ya = m.d * rect.origin.y + m.ty;
    O2Float yb = m.d * (rect.origin.y + rect.size.height) + m.ty;
    O2Float edges[4] = {MIN(xa, xb), MAX(xa, xb), MIN(ya, yb), MAX(ya, yb)};
    int pixels[4];
    for (int i = 0; i < 4; i++) {
        if (!(fabs(edges[i]) < 1.0e6))
            return NO;
        pixels[i] = (int) lround(edges[i]);
        if (fabs(edges[i] - pixels[i]) > epsilon)
            return NO;
    }

    int x0 = MAX(pixels[0], MAX(self->_vpx, 0));
    int x1 = MIN(pixels[1],
                 MIN(self->_vpx + self->_vpwidth, (int) O2ImageGetWidth(surface)));
    int y0 = MAX(pixels[2], MAX(self->_vpy, 0));
    int y1 = MIN(pixels[3], MIN(self->_vpy + self->_vpheight,
                                (int) O2ImageGetHeight(surface)));
    if (x0 >= x1 || y0 >= y1)
        return YES;
    if (!clipCoverageAvailable(self, x1, y1))
        return NO;
    O2ContextBuiltinAddDamage(self, O2RectMake(x0, y0, x1 - x0, y1 - y0));

    O2argb8u pixel;
    O2PaintReadSpan_argb8u_PRE(paint, x0, y0, &pixel, 1);
    O2FillRowInfo info;
    memcpy(&info.color, &pixel, 4);
    BOOL blend = gState->_blendMode == kO2BlendModeNormal &&
                 info.color >> 24 != 255;
    if (blend && info.color == 0)
        return YES;

    uint8_t *bytes = O2SurfaceGetPixelBytes(surface);
    size_t bytesPerRow = O2ImageGetBytesPerRow(surface);
    for (int y = y0; y < y1; y++)
        writeClippedRow((uint32_t *) (bytes + y * bytesPerRow) + x0, x1 - x0,
                        clipCoverage(self, x0, y),
                        blend ? writeColorOverRun : writeColorRun, &info);
    return YES;
}

- (void) drawPath: (O2PathDrawingMode) drawingMode {
    O2GState *gState = O2ContextCurrentGState(self);

    O2RasterizerSetShouldAntialias(self, gState->_shouldAntialias,
                                   gState->_antialiasingQuality);

    /* Path construction is affected by the CTM, and the stroke pen is affected
     * by the CTM , this means path points and the stroke can be affected by
     * different transforms as the CTM can change during path construction and
     * before stroking. For example, creation of transformed shapes which are
     * drawn using an untransformed pen. The current tesselator expects
     * everything to be in user coordinates and it tesselates from there into
     * device space, but the path points are already in base coordinates. So,
     * path points are brought from base coordinates into the active coordinate
     * space using an inverted transform and then everything is tesselated using
     * the CTM into device space.  */

    O2AffineTransform userToSurfaceMatrix = gState->_deviceSpaceTransform;

    O2PathApplyTransform(_path,
                         O2AffineTransformInvert(gState->_userSpaceTransform));
    VGPath *vgPath = [[VGPath alloc] initWithKGPath: _path];

    if (drawingMode != kO2PathStroke) {
        O2AffineTransform surfaceToPaintMatrix =
                userToSurfaceMatrix; // context->m_pathUserToSurface *
                                     // context->m_fillPaintToUser;

        surfaceToPaintMatrix = O2AffineTransformInvert(surfaceToPaintMatrix);

        O2Paint *paint =
                paintFromColor(self, gState->_fillColor, surfaceToPaintMatrix);

        if ((drawingMode == kO2PathFill || drawingMode == kO2PathEOFill) &&
            fillRectPixelForPixel(self, gState, paint, userToSurfaceMatrix))
            O2PaintRelease(paint);
        else {
            O2ContextSetupPaintAndBlendMode(self, paint, gState->_blendMode);
            O2PaintRelease(paint);

            VGPathFill(vgPath, userToSurfaceMatrix, self);

            VGFillRuleMask fillRule = (drawingMode == kO2PathFill ||
                                       drawingMode == kO2PathFillStroke)
                                              ? VG_NON_ZERO
                                              : VG_EVEN_ODD;

            O2DContextClipAndFillEdges(self, fillRule);
        }
    }

    if (drawingMode >= kO2PathStroke) {
        if (gState->_lineWidth > 0.0f) {
            O2AffineTransform surfaceToPaintMatrix =
                    userToSurfaceMatrix; // = context->m_pathUserToSurface *
                                         // context->m_strokePaintToUser;

            surfaceToPaintMatrix =
                    O2AffineTransformInvert(surfaceToPaintMatrix);

            O2Paint *paint = paintFromColor(self, gState->_strokeColor,
                                            surfaceToPaintMatrix);
            O2ContextSetupPaintAndBlendMode(self, paint, gState->_blendMode);
            O2PaintRelease(paint);

            O2RasterizerClear(self);

            VGPathStroke(vgPath, userToSurfaceMatrix, self,
                         gState->_dashLengths, gState->_dashLengthsCount,
                         gState->_dashPhase,
                         YES /* context->m_strokeDashPhaseReset ? YES : NO*/,
                         gState->_lineWidth, gState->_lineCap,
                         gState->_lineJoin, RI_MAX(gState->_miterLimit, 1.0f));

            O2DContextClipAndFillEdges(self, VG_NON_ZERO);
        }
    }

    O2ContextSetPaint(self, nil);
    [vgPath release];
    O2RasterizerClear(self);
    O2PathReset(_path);
}

- (void) showGlyphs: (const O2Glyph *) glyphs
           advances: (const O2Size *) advances
              count: (NSUInteger) count
{
#if 0
   O2FontRef font=O2ContextCurrentGState(self)->_font;
   int i;
   
   for(i=0;i<count;i++){
    O2Glyph    glyph=glyphs[i];
    O2ImageRef stencil;
   }
#endif
}

// A coordinate as a whole device pixel, clamped far beyond any surface so that
// a huge value cannot overflow; NO for NaN.
static BOOL copyBitsPixel(O2Float value, long *pixel) {
    if (isnan(value))
        return NO;
    *pixel = lround(MAX(MIN(value, (O2Float) 1e9), (O2Float) -1e9));
    return YES;
}

// What NSCopyBits and so -[NSView scrollRect:by:] ask for: the pixels of rect
// are copied to the rectangle of the same size at point, both in user space,
// by whole device pixels (the offset is rounded to them). What would land off
// the surface is left out; the clip is not consulted. The rectangle is taken in
// the context's current state: Darling keeps no graphics state under the number
// gState, so the documented source state cannot be looked up. A rotation other
// than a quarter turn moves the device bounding box of rect.
- (void) copyBitsInRect: (O2Rect) rect
                toPoint: (O2Point) point
                 gState: (int) gState
{
    O2Surface *surface = [_layerStack count] > 0
            ? O2LayerGetSurface([_layerStack lastObject])
            : _surface;
    O2AffineTransform toDevice = O2ContextGetUserSpaceToDeviceSpaceTransform(self);
    uint8_t *pixels = O2SurfaceGetPixelBytes(surface);
    size_t bitsPerPixel = O2ImageGetBitsPerPixel((O2ImageRef) surface);

    if (pixels == NULL || bitsPerPixel == 0 || bitsPerPixel % 8 != 0)
        return;

    size_t bytesPerPixel = bitsPerPixel / 8;
    size_t bytesPerRow = O2SurfaceGetBytesPerRow(surface);
    long width = (long) O2ImageGetWidth((O2ImageRef) surface);
    long height = (long) O2ImageGetHeight((O2ImageRef) surface);

    // the device box of rect, and the offset as the linear part of the
    // transform makes it
    O2Point corners[4] = {
        O2PointApplyAffineTransform(O2PointMake(O2RectGetMinX(rect), O2RectGetMinY(rect)), toDevice),
        O2PointApplyAffineTransform(O2PointMake(O2RectGetMaxX(rect), O2RectGetMinY(rect)), toDevice),
        O2PointApplyAffineTransform(O2PointMake(O2RectGetMaxX(rect), O2RectGetMaxY(rect)), toDevice),
        O2PointApplyAffineTransform(O2PointMake(O2RectGetMinX(rect), O2RectGetMaxY(rect)), toDevice),
    };
    O2Float minX = corners[0].x, maxX = corners[0].x;
    O2Float minY = corners[0].y, maxY = corners[0].y;
    for (int i = 1; i < 4; i++) {
        minX = fmin(minX, corners[i].x);
        maxX = fmax(maxX, corners[i].x);
        minY = fmin(minY, corners[i].y);
        maxY = fmax(maxY, corners[i].y);
    }
    O2Float offsetX = point.x - rect.origin.x, offsetY = point.y - rect.origin.y;
    long left, right, top, bottom, dx, dy;

    if (!copyBitsPixel(minX, &left) || !copyBitsPixel(maxX, &right) ||
        !copyBitsPixel(minY, &top) || !copyBitsPixel(maxY, &bottom) ||
        !copyBitsPixel(toDevice.a * offsetX + toDevice.c * offsetY, &dx) ||
        !copyBitsPixel(toDevice.b * offsetX + toDevice.d * offsetY, &dy))
        return;

    if (dx == 0 && dy == 0)
        return;

    // the pixels of the box that exist and land on the surface
    long fromLeft = MAX(MAX(left, 0L), -dx), fromRight = MIN(MIN(right, width), width - dx);
    long fromTop = MAX(MAX(top, 0L), -dy), fromBottom = MIN(MIN(bottom, height), height - dy);

    if (fromLeft >= fromRight || fromTop >= fromBottom)
        return;
    // Also in a transparency layer, whose damage decides what it composites.
    O2ContextBuiltinAddDamage(self, O2RectMake(fromLeft + dx, fromTop + dy, fromRight - fromLeft,
                                               fromBottom - fromTop));

    // rows are copied in the order that never reads one already written
    for (long i = 0; i < fromBottom - fromTop; i++) {
        long row = dy > 0 ? fromBottom - 1 - i : fromTop + i;

        memmove(pixels + (row + dy) * bytesPerRow + (fromLeft + dx) * bytesPerPixel,
                pixels + row * bytesPerRow + fromLeft * bytesPerPixel,
                (fromRight - fromLeft) * bytesPerPixel);
    }
}

- (void) drawShading: (O2Shading *) shading {
    O2GState *gState = O2ContextCurrentGState(self);
    O2ClipState *clipState = O2GStateClipState(gState);
    O2Paint *paint;

    O2RasterizerSetShouldAntialias(self, gState->_shouldAntialias,
                                   gState->_antialiasingQuality);

    if ([shading isConic]) {
        paint = [[O2Paint_conicGradient alloc]
                initWithShading: shading
                deviceTransform: gState->_deviceSpaceTransform];
        // a colour space the ramp cannot turn into colours draws nothing
        if (paint == nil)
            return;
    } else if ([shading isAxial])
        paint = [[O2Paint_axialGradient alloc]
                initWithShading: shading
                deviceTransform: gState->_deviceSpaceTransform];
    else
        paint = [[O2Paint_radialGradient alloc]
                initWithShading: shading
                deviceTransform: gState->_deviceSpaceTransform];

    O2ContextSetupPaintAndBlendMode(self, paint, gState->_blendMode);
    O2PaintRelease(paint);

    switch (O2ClipStateGetType(clipState)) {

    case O2ClipStateTypeOnePath:
    case O2ClipStateTypeOneRectOnePath:;
        VGPath *vgPath =
                [[VGPath alloc] initWithKGPath: O2ClipStateOnePath(clipState)];
        VGPathFill(vgPath, O2AffineTransformIdentity, self);
        // the edges are copies, the path is not needed past the fill
        [vgPath release];
        break;

    default:
    case O2ClipStateTypeNone:
    case O2ClipStateTypeOneRect:
    case O2ClipStateTypeOneRectManyPaths:
    case O2ClipStateTypeManyPaths:
    case O2ClipStateTypeManyPathsAndMasks:
        O2DContextAddEdge(self, O2PointMake(0, 0),
                          O2PointMake(0, O2ImageGetHeight(_surface)));
        O2DContextAddEdge(self, O2PointMake(O2ImageGetWidth(_surface), 0),
                          O2PointMake(O2ImageGetWidth(_surface),
                                      O2ImageGetHeight(_surface)));
        break;
    }

    O2DContextClipAndFillEdges(self, VG_NON_ZERO);
    O2ContextSetPaint(self, nil);
    O2RasterizerClear(self);
}

static inline O2AffineTransform
createImageToSurfaceTransform(O2ImageRef image, O2Rect rect,
                              O2AffineTransform deviceTransform)
{
    O2AffineTransform result =
            O2AffineTransformMakeTranslation(rect.origin.x, rect.origin.y);

    result = O2AffineTransformScale(
            result, rect.size.width / (O2Float) O2ImageGetWidth(image),
            rect.size.height / (O2Float) O2ImageGetHeight(image));
    result = O2AffineTransformConcat(result, deviceTransform);

    O2AffineTransform i2u =
            O2AffineTransformMakeTranslation(0, O2ImageGetHeight(image));
    i2u = O2AffineTransformScale(i2u, 1, -1);

    result = O2AffineTransformConcat(i2u, result);

    return result;
}

/* An image drawn pixel for pixel (moved by whole pixels, perhaps flipped)
   and clipped, as a GL frame or a window's contents are: its
   rows are copied, not resampled and blended a pixel at a time. Images in
   the surface's order (BGRA) are copied as they are, RGBA ones swapped. */
ONYX2D_STATIC BOOL drawImagePixelForPixel(O2Context_builtin *self,
                                          O2Image *image,
                                          O2AffineTransform imageToSurface)
{
    O2GState *gState = O2ContextCurrentGState(self);
    O2Surface *surface = self->_surface;
    const O2Float epsilon = 1.0e-4;

    if (O2ImageGetMask(image) != NULL || O2ImageIsMask(image) ||
        O2ImageGetDecode(image) != NULL ||
        [self->_layerStack count] > 0 || !(gState->_alpha >= 0 && gState->_alpha <= 1) ||
        (gState->_blendMode != kO2BlendModeNormal &&
         (gState->_blendMode != kO2BlendModeCopy || gState->_alpha != 1)))
        return NO;
    if (fabs(imageToSurface.a - 1) > epsilon || imageToSurface.b != 0 ||
        imageToSurface.c != 0 || fabs(fabs(imageToSurface.d) - 1) > epsilon)
        return NO;
    int tx = (int) lround(imageToSurface.tx);
    int ty = (int) lround(imageToSurface.ty);
    if (fabs(imageToSurface.tx - tx) > epsilon ||
        fabs(imageToSurface.ty - ty) > epsilon)
        return NO;
    BOOL flipped = imageToSurface.d < 0;

    if (!surfaceIsDirectARGB(surface))
        return NO;

    O2BitmapInfo info = O2ImageGetBitmapInfo(image);
    O2BitmapInfo alpha = info & kO2BitmapAlphaInfoMask;
    O2BitmapInfo order = info & kO2BitmapByteOrderMask;
    BOOL swap, opaque;
    if (O2ImageGetBitsPerComponent(image) != 8 ||
        O2ImageGetBitsPerPixel(image) != 32 ||
        O2ColorSpaceGetModel(O2ImageGetColorSpace(image)) !=
                kO2ColorSpaceModelRGB)
        return NO;
    if (order == kO2BitmapByteOrder32Little &&
        (alpha == kO2ImageAlphaPremultipliedFirst ||
         alpha == kO2ImageAlphaNoneSkipFirst)) {
        swap = NO;
        opaque = alpha == kO2ImageAlphaNoneSkipFirst;
    } else if ((order == kO2BitmapByteOrderDefault ||
                order == kO2BitmapByteOrder32Big) &&
               (alpha == kO2ImageAlphaPremultipliedLast ||
                alpha == kO2ImageAlphaNoneSkipLast)) {
        swap = YES;
        opaque = alpha == kO2ImageAlphaNoneSkipLast;
    } else
        return NO;

    int width = (int) O2ImageGetWidth(image);
    int height = (int) O2ImageGetHeight(image);
    size_t bytesPerRow = O2ImageGetBytesPerRow(image);
    const uint8_t *bytes = [image directBytes];
    if (bytes == NULL || [[image directData] length] < bytesPerRow * height)
        return NO;

    BOOL blend = !opaque && gState->_blendMode == kO2BlendModeNormal;

    /* The image's pixels in the surface, within the clip. Blended, its clear
       pixels change nothing and are left out when they are known. */
    int left = tx, right = tx + width, top = flipped ? ty - height : ty,
        bottom = top + height;
    size_t content[4];
    if (blend && O2ImageGetScannedContentBounds(image, content)) {
        left = tx + (int) content[0];
        right = tx + (int) content[2];
        top = flipped ? ty - (int) content[3] : ty + (int) content[1];
        bottom = flipped ? ty - (int) content[1] : ty + (int) content[3];
    }
    int x0 = MAX(left, MAX(self->_vpx, 0));
    int x1 = MIN(right,
                 MIN(self->_vpx + self->_vpwidth, (int) O2ImageGetWidth(surface)));
    int y0 = MAX(top, MAX(self->_vpy, 0));
    int y1 = MIN(bottom, MIN(self->_vpy + self->_vpheight,
                             (int) O2ImageGetHeight(surface)));
    if (x0 >= x1 || y0 >= y1)
        return YES;
    if (!clipCoverageAvailable(self, x1, y1))
        return NO;
    O2ContextBuiltinAddDamage(self, O2RectMake(x0, y0, x1 - x0, y1 - y0));

    uint8_t *pixels = O2SurfaceGetPixelBytes(surface);
    size_t surfaceBytesPerRow = O2ImageGetBytesPerRow(surface);
    uint32_t opacity = (uint32_t) lround(gState->_alpha * 255);
    int count = x1 - x0;

    for (int y = y0; y < y1; y++) {
        int row = flipped ? ty - y - 1 : y - ty;
        O2ImageRowInfo info = {
                (const uint32_t *) (bytes + row * bytesPerRow) + (x0 - tx),
                swap, opaque, blend, opacity};
        uint32_t *to = (uint32_t *) (pixels + y * surfaceBytesPerRow) + x0;

        writeClippedRow(to, count, clipCoverage(self, x0, y), writeImageRowRun,
                        &info);
    }
    return YES;
}

// The coverage that a sample of a mask image gives to the pixels it covers:
// the alpha of an image that has one, the value of a gray image, and the
// inverse of an image mask (whose sample 0 marks the area to paint).
static uint8_t O2ClipMaskCoverage(O2Image *image, O2argb8u pixel) {
    if (O2ImageIsMask(image))
        return 255 - pixel.r;

    switch (O2ImageGetAlphaInfo(image)) {
    case kO2ImageAlphaPremultipliedLast:
    case kO2ImageAlphaPremultipliedFirst:
    case kO2ImageAlphaLast:
    case kO2ImageAlphaFirst:
    case kO2ImageAlphaOnly:
        return pixel.a;
    default:
        return (pixel.r + pixel.g + pixel.b) / 3;
    }
}

// The coverage of up to two rows of a mask image, each
// read and converted once, so that the device pixels sampling the same rows
// do not decode them again. Without row storage (a rotated mask, or no
// memory) single samples are read. Pomlet 13eb4405, 815cedf8.
typedef struct {
    O2Image *image;
    long width;
    long height;
    O2argb8u *pixels;
    uint8_t *coverage;
    long rowIndex[2];
    int nextSlot;
} O2ClipMaskRows;

static uint8_t O2ClipMaskRowsAt(O2ClipMaskRows *rows, long u, long v) {
    if (rows->coverage == NULL) {
        O2argb8u pixel;
        O2argb8u *direct =
                O2Image_read_argb8u(rows->image, (int) u, (int) v, &pixel, 1);

        return O2ClipMaskCoverage(rows->image,
                                  direct != NULL ? direct[0] : pixel);
    }

    for (int slot = 0; slot < 2; slot++)
        if (rows->rowIndex[slot] == v)
            return rows->coverage[slot * rows->width + u];

    int slot = rows->nextSlot;
    uint8_t *line = rows->coverage + slot * rows->width;
    O2argb8u *pixels = O2Image_read_argb8u(rows->image, 0, (int) v,
                                           rows->pixels, (int) rows->width);

    if (pixels == NULL)
        pixels = rows->pixels;
    for (long i = 0; i < rows->width; i++)
        line[i] = O2ClipMaskCoverage(rows->image, pixels[i]);

    rows->rowIndex[slot] = v;
    rows->nextSlot = 1 - slot;
    return line[u];
}

// The coverage of the mask image at a point of it. A
// scaled mask is interpolated between the four nearest samples, as an image
// drawn at that quality is, unless the context's interpolation quality is
// none; a point on a sample's centre needs no interpolation. Pomlet
// ebb94038, 3014196f.
static uint8_t O2ClipMaskSample(O2ClipMaskRows *rows, O2Point p,
                                BOOL interpolate)
{
    if (!(p.x >= 0 && p.y >= 0 && p.x < rows->width && p.y < rows->height))
        return 0;
    if (!interpolate)
        return O2ClipMaskRowsAt(rows, (long) p.x, (long) p.y);

    O2Float u = p.x - 0.5, v = p.y - 0.5;
    long iu = (long) floor(u), iv = (long) floor(v);
    O2Float fx = u - iu, fy = v - iv;
    long u0 = MAX(0, iu), u1 = MIN(rows->width - 1, iu + 1);
    long v0 = MAX(0, iv), v1 = MIN(rows->height - 1, iv + 1);

    if (fx == 0 && fy == 0)
        return O2ClipMaskRowsAt(rows, u0, v0);

    O2Float top = O2ClipMaskRowsAt(rows, u0, v0) * (1 - fx) +
                  O2ClipMaskRowsAt(rows, u1, v0) * fx;
    O2Float bottom = O2ClipMaskRowsAt(rows, u0, v1) * (1 - fx) +
                     O2ClipMaskRowsAt(rows, u1, v1) * fx;

    return (uint8_t) floor(top * (1 - fy) + bottom * fy + 0.5);
}

static BOOL O2AffineTransformIsUsable(O2AffineTransform t) {
    O2Float determinant = t.a * t.d - t.b * t.c;

    return isfinite(t.a) && isfinite(t.b) && isfinite(t.c) && isfinite(t.d) &&
           isfinite(t.tx) && isfinite(t.ty) && isfinite(determinant) &&
           determinant != 0;
}

// Clipping to a mask keeps only the area of the mask image, weighted by its
// coverage, so the result is kept per device pixel and multiplied into what
// earlier masks left. Where a pixel of the surface falls outside the image
// nothing is painted.
static BOOL O2ContextDeviceClipToMask_builtin(O2Context_builtin *self,
                                              O2ClipPhase *phase)
{
    O2Image *image = O2ClipPhaseObject(phase);
    size_t imageWidth = O2ImageGetWidth(image);
    size_t imageHeight = O2ImageGetHeight(image);
    size_t width = O2ImageGetWidth(self->_surface);
    size_t height = O2ImageGetHeight(self->_surface);
    O2Rect rect = O2ClipPhaseRect(phase);
    BOOL degenerate = imageWidth == 0 || imageHeight == 0 ||
                      imageWidth > INT_MAX || imageHeight > INT_MAX ||
                      rect.size.width == 0 || rect.size.height == 0;
    O2AffineTransform imageToSurface = O2AffineTransformIdentity;
    O2AffineTransform surfaceToImage = O2AffineTransformIdentity;

    // A singular or non-finite mapping covers no pixel.
    // Pomlet 57daa1e9.
    if (!degenerate) {
        imageToSurface = createImageToSurfaceTransform(
                image, rect, O2ClipPhaseTransform(phase));
        surfaceToImage = O2AffineTransformInvert(imageToSurface);
        degenerate = !O2AffineTransformIsUsable(imageToSurface) ||
                     !O2AffineTransformIsUsable(surfaceToImage);
    }

    // The area of the image on the surface, in whole pixels, one more on
    // each side for rounding, and only inside the
    // viewport: nothing is drawn outside it.
    O2Float minX = 0, maxX = 0, minY = 0, maxY = 0;

    if (!degenerate) {
        O2Point corners[4] = {
            O2PointMake(0, 0), O2PointMake(imageWidth, 0),
            O2PointMake(imageWidth, imageHeight), O2PointMake(0, imageHeight)};

        for (int i = 0; i < 4; i++) {
            O2Point p = O2PointApplyAffineTransform(corners[i], imageToSurface);

            if (i == 0 || p.x < minX)
                minX = p.x;
            if (i == 0 || p.x > maxX)
                maxX = p.x;
            if (i == 0 || p.y < minY)
                minY = p.y;
            if (i == 0 || p.y > maxY)
                maxY = p.y;
        }
    }

    O2Float left = MAX(0, self->_vpx);
    O2Float top = MAX(0, self->_vpy);
    O2Float right = MIN((O2Float) width, (O2Float) self->_vpx + self->_vpwidth);
    O2Float bottom =
            MIN((O2Float) height, (O2Float) self->_vpy + self->_vpheight);
    long x0 = degenerate ? 0 : (long) MAX(left, MIN(right, floor(minX) - 1));
    long x1 = degenerate ? 0 : (long) MAX(left, MIN(right, ceil(maxX) + 1));
    long y0 = degenerate ? 0 : (long) MAX(top, MIN(bottom, floor(minY) - 1));
    long y1 = degenerate ? 0 : (long) MAX(top, MIN(bottom, ceil(maxY) + 1));

    // An unscaled mask moved by whole pixels, perhaps
    // flipped, maps each device pixel onto one sample, so its rows are read
    // as spans. Pomlet f3b52fc0.
    O2AffineTransform s = surfaceToImage;
    BOOL aligned = !degenerate && s.a == 1 && s.b == 0 && s.c == 0 &&
                   (s.d == 1 || s.d == -1) && floor(s.tx) == s.tx &&
                   floor(s.ty) == s.ty && fabs(s.tx) < INT_MAX / 2 &&
                   fabs(s.ty) < INT_MAX / 2;

    if (aligned) {
        long imageTop = s.d == 1 ? (long) -s.ty : (long) s.ty - (long) imageHeight;

        x0 = MAX(x0, MIN(x1, (long) -s.tx));
        x1 = MAX(x0, MIN(x1, (long) imageWidth - (long) s.tx));
        y0 = MAX(y0, MIN(y1, imageTop));
        y1 = MAX(y0, MIN(y1, imageTop + (long) imageHeight));
    }

    O2Surface *mask = O2ContextClipMaskForWriting(self, x0, y0, x1, y1);

    if (mask == nil) {
        O2ContextClipAway(self);
        return NO;
    }

    uint8_t *bytes = O2SurfaceGetPixelBytes(mask);
    size_t bytesPerRow = O2SurfaceGetBytesPerRow(mask);
    O2ClipMaskRows rows = {
        .image = image,
        .width = (long) imageWidth,
        .height = (long) imageHeight,
        .rowIndex = {-1, -1}};

    if (!degenerate && s.b == 0 && s.c == 0) {
        rows.pixels = malloc(imageWidth * sizeof(O2argb8u));
        rows.coverage = malloc(imageWidth * 2);
        if (rows.pixels == NULL || rows.coverage == NULL) {
            free(rows.pixels);
            free(rows.coverage);
            rows.pixels = NULL;
            rows.coverage = NULL;
        }
    }

    BOOL interpolate =
            O2ContextCurrentGState(self)->_interpolationQuality !=
            kO2InterpolationNone;

    for (long y = y0; y < y1 && x0 < x1; y++) {
        uint8_t *line = bytes + y * bytesPerRow;

        if (aligned && rows.pixels != NULL) {
            long v = s.d == 1 ? y + (long) s.ty : (long) s.ty - y - 1;
            long u = x0 + (long) s.tx;
            int length = (int) (x1 - x0);
            O2argb8u *pixels = O2Image_read_argb8u(image, (int) u, (int) v,
                                                   rows.pixels, length);

            if (pixels == NULL)
                pixels = rows.pixels;
            for (long x = 0; x < length; x++)
                line[x0 + x] = (line[x0 + x] *
                                (unsigned) O2ClipMaskCoverage(image, pixels[x]) +
                                127) / 255;
            continue;
        }

        for (long x = x0; x < x1; x++) {
            O2Point p = O2PointApplyAffineTransform(
                    O2PointMake(x + 0.5, y + 0.5), surfaceToImage);

            line[x] = (line[x] *
                       (unsigned) O2ClipMaskSample(&rows, p, interpolate) +
                       127) / 255;
        }
    }
    free(rows.pixels);
    free(rows.coverage);
    return YES;
}

ONYX2D_STATIC void releaseConvertedBytes(void *info, const void *data, size_t size) {
    free(info);
}

/* The colour profile an image or surface is interpreted in: its own for the named spaces, sRGB for an unnamed RGB
   (device) space. Spaces without a profile (device gray, CMYK, indexed ...) are not converted. */
ONYX2D_STATIC BOOL profileForImageSpace(O2ColorSpaceRef space,
                                        CFStringRef *name,
                                        O2ColorProfile *profile)
{
    *name = O2ColorSpaceGetName(space);
    if (*name != NULL)
        return O2ColorSpaceGetColorProfile(space, profile);
    if (O2ColorSpaceGetModel(space) != kO2ColorSpaceModelRGB)
        return NO;
    *name = CFSTR("kCGColorSpaceSRGB");
    return O2ColorProfileForName("kCGColorSpaceSRGB", profile);
}

/* An image drawn into a surface of another profiled space is converted to the surface's space first, as a colour
   is (see paintFromColor). Returns the converted copy, or NULL when the image can be drawn as it is. The copy is
   8-bit premultiplied RGBA; for a gray surface every channel holds the converted gray value. */
ONYX2D_STATIC O2ImageRef createImageInSurfaceSpace(O2Context_builtin *self,
                                                   O2ImageRef image)
{
    O2ColorSpaceRef surfaceSpace = O2ImageGetColorSpace(self->_surface);
    O2ColorSpaceRef imageSpace = O2ImageGetColorSpace(image);
    CFStringRef surfaceName, imageName;
    O2ColorProfile surfaceProfile, imageProfile;

    if (imageSpace == NULL || surfaceSpace == NULL || O2ImageGetMask(image) != NULL)
        return NULL;
    if (!profileForImageSpace(surfaceSpace, &surfaceName, &surfaceProfile) ||
        !profileForImageSpace(imageSpace, &imageName, &imageProfile) ||
        CFEqual(surfaceName, imageName))
        return NULL;

    size_t width = O2ImageGetWidth(image), height = O2ImageGetHeight(image);
    if (width == 0 || height == 0 || width > SIZE_MAX / 4 / height)
        return NULL;

    uint8_t *bytes = malloc(width * height * 4);
    O2argb32f *span = malloc(width * sizeof(O2argb32f));
    if (bytes == NULL || span == NULL) {
        free(bytes);
        free(span);
        return NULL;
    }

    for (size_t y = 0; y < height; y++) {
        O2argb32f *row = O2Image_read_argb32f(image, 0, (int) y, span, (int) width);
        if (row == NULL)
            row = span;
        uint8_t *out = bytes + y * width * 4;

        for (size_t x = 0; x < width; x++, out += 4) {
            O2argb32f pixel = row[x];
            double in[3] = {0, 0, 0}, result[3] = {0, 0, 0};

            if (pixel.a > 0) {
                in[0] = pixel.r / pixel.a;
                in[1] = imageProfile.isGray ? 0 : pixel.g / pixel.a;
                in[2] = imageProfile.isGray ? 0 : pixel.b / pixel.a;
                O2ColorProfileConvert(&imageProfile, &surfaceProfile, in, result);
            }
            if (surfaceProfile.isGray)
                result[1] = result[2] = result[0];
            for (int i = 0; i < 3; i++)
                out[i] = O2ByteFromFloat(RI_CLAMP(result[i], 0.0, 1.0) * pixel.a);
            out[3] = O2ByteFromFloat(pixel.a);
        }
    }
    free(span);

    O2ColorSpaceRef resultSpace = surfaceProfile.isGray ? O2ColorSpaceCreateDeviceRGB()
                                                        : O2ColorSpaceRetain(surfaceSpace);
    O2DataProviderRef provider = O2DataProviderCreateWithData(bytes, bytes, width * height * 4, releaseConvertedBytes);
    O2ImageRef converted = O2ImageCreate(width, height, 8, 32, width * 4, resultSpace, kO2ImageAlphaPremultipliedLast,
                                         provider, NULL, O2ImageGetShouldInterpolate(image),
                                         kO2RenderingIntentDefault);
    O2DataProviderRelease(provider);
    O2ColorSpaceRelease(resultSpace);
    return converted;
}

- (void) drawImage: (O2Image *) image inRect: (O2Rect) rect {
    O2ImageRef converted = createImageInSurfaceSpace(self, image);

    if (converted != NULL) {
        [self drawImageAsIs: converted inRect: rect];
        O2ImageRelease(converted);
        return;
    }
    [self drawImageAsIs: image inRect: rect];
}

- (void) drawImageAsIs: (O2Image *) image inRect: (O2Rect) rect {
    O2GState *gState = O2ContextCurrentGState(self);
    O2ImageRef softMask = O2ImageGetMask(image);

    O2AffineTransform imageToSurface = createImageToSurfaceTransform(
            image, rect, gState->_deviceSpaceTransform);
    if (drawImagePixelForPixel(self, image, imageToSurface))
        return;
    O2AffineTransform maskToSurface;

    if (softMask == NULL)
        maskToSurface = O2AffineTransformIdentity;
    else
        maskToSurface = createImageToSurfaceTransform(
                softMask, rect, gState->_deviceSpaceTransform);

    // transform image corners into the surface space
    O2Point p0 = O2PointMake(0, 0);
    O2Point p1 = O2PointMake(0, (O2Float) O2ImageGetHeight(image));
    O2Point p2 = O2PointMake((O2Float) O2ImageGetWidth(image),
                             (O2Float) O2ImageGetHeight(image));
    O2Point p3 = O2PointMake((O2Float) O2ImageGetWidth(image), 0);
    p0 = O2PointApplyAffineTransform(p0, imageToSurface);
    p1 = O2PointApplyAffineTransform(p1, imageToSurface);
    p2 = O2PointApplyAffineTransform(p2, imageToSurface);
    p3 = O2PointApplyAffineTransform(p3, imageToSurface);

    O2RasterizerSetShouldAntialias(self, gState->_shouldAntialias,
                                   gState->_antialiasingQuality);

    // FIX, adjustable, do we even need this ??
    O2AffineTransform fillPaintToUser = O2AffineTransformIdentity;

    O2AffineTransform surfaceToPaintMatrix =
            O2AffineTransformConcat(imageToSurface, fillPaintToUser);

    surfaceToPaintMatrix = O2AffineTransformInvert(surfaceToPaintMatrix);

    O2Paint *paint =
            paintFromColor(self, gState->_fillColor, surfaceToPaintMatrix);
    O2InterpolationQuality iq;
    if (gState->_interpolationQuality == kO2InterpolationDefault)
        iq = kO2InterpolationLow;
    else
        iq = gState->_interpolationQuality;

    O2Paint *imagePaint = [[O2Paint_image allocWithZone: NULL]
                   initWithImage: image
                            mask: softMask
                            mode: VG_DRAW_IMAGE_NORMAL
                           paint: paint
            interpolationQuality: iq
                  surfaceToImage: O2AffineTransformInvert(imageToSurface)
                   surfaceToMask: O2AffineTransformInvert(maskToSurface)];

    if ([imagePaint isKindOfClass: [O2Paint_image class]]) {
        [(O2Paint_image *)imagePaint setAlpha: gState->_alpha];
    }

    O2ContextSetupPaintAndBlendMode(self, imagePaint, gState->_blendMode);

    O2PaintRelease(paint);
    O2PaintRelease(imagePaint);

    O2DContextAddEdge(self, p0, p1);
    O2DContextAddEdge(self, p1, p2);
    O2DContextAddEdge(self, p2, p3);
    O2DContextAddEdge(self, p3, p0);
    O2DContextClipAndFillEdges(self, VG_EVEN_ODD);

    O2ContextSetPaint(self, nil);

    O2RasterizerClear(self);
}

- (void) drawLayer: (O2LayerRef) layer inRect: (O2Rect) rect {
    O2ImageRef image = O2LayerGetSurface(layer);

    [self drawImage: image inRect: rect];
}

void O2RasterizerSetViewport(O2Context_builtin *self, int x, int y, int width,
                             int height)
{
    RI_ASSERT(vpwidth >= 0 && vpheight >= 0);
    self->_vpx = x;
    self->_vpy = y;
    self->_vpwidth = width;
    self->_vpheight = height;
}

void O2RasterizerClear(O2Context_builtin *self) {
    int i;
    for (i = 0; i < self->_edgeCount; i++)
        NSZoneFree(NULL, self->_edges[i]);

    self->_edgeCount = 0;
}

void O2DContextAddEdge(O2Context_builtin *self, const O2Point v0,
                       const O2Point v1)
{

    if (v0.y == v1.y)
        return; // skip horizontal edges (they don't affect rasterization since
                // we scan horizontally)

    if (v0.y < self->_vpy && v1.y < self->_vpy) // ignore below miny
        return;

    int MaxY = self->_vpy + self->_vpheight;

    if (v0.y >= MaxY && v1.y >= MaxY) // ignore above maxy
        return;

    Edge *edge = NSZoneMalloc(NULL, sizeof(Edge));
    if (self->_edgeCount + 1 >= self->_edgeCapacity) {
        self->_edgeCapacity *= 2;
        self->_edges = NSZoneRealloc(NULL, self->_edges,
                                     self->_edgeCapacity * sizeof(Edge *));
        self->_sortCache =
                NSZoneRealloc(NULL, self->_sortCache,
                              (self->_edgeCapacity / 2 + 1) * sizeof(Edge *));
    }
    self->_edges[self->_edgeCount] = edge;
    self->_edgeCount++;

    if (v0.y < v1.y) { // edge is going upward
        edge->v0 = v0;
        edge->v1 = v1;
        edge->direction = 1;
    } else { // edge is going downward
        edge->v0 = v1;
        edge->v1 = v0;
        edge->direction = -1;
    }

    edge->next = NULL;
}

// Returns a radical inverse of a given integer for Hammersley point set.
ONYX2D_STATIC double radicalInverseBase2(unsigned int i) {
    if (i == 0)
        return 0.0;
    double p = 0.0;
    double f = 0.5f;
    double ff = f;
    unsigned int j;
    for (j = 0; j < 32; j++) {
        if (i & (1 << j))
            p += f;
        f *= ff;
    }
    return p;
}

void O2RasterizerSetShouldAntialias(O2Context_builtin *self, BOOL antialias,
                                    int quality)
{
    quality = RI_INT_CLAMP(quality, 1, MAX_SAMPLES);

    self->alias = (!antialias || quality == 1) ? YES : NO;

#if 0
   {
    self->numSamples=1;
			self->samplesX[0] = 0.5;
			self->samplesInitialY = 0.5;
			self->samplesDeltaY = 0;
			self->samplesWeight = MAX_SAMPLES;
   }
   else
#endif

    if (self->numSamples == quality)
        return;

    int shift;
    int numberOfSamples = 1;

    for (shift = 0; numberOfSamples < quality; shift++)
        numberOfSamples <<= 1;

    // quality is a hint and may not match the number of samples, recheck for
    // optimization
    if (self->numSamples == numberOfSamples)
        return;

    self->sampleSizeShift = shift;
    self->numSamples = numberOfSamples;

    self->samplesInitialY = ((O2Float)(0.5f)) / (O2Float) numberOfSamples;
    self->samplesDeltaY = ((O2Float)(1.0f)) / (O2Float) numberOfSamples;

    int i;
    for (i = 0; i < numberOfSamples; i++) {
        self->samplesX[i] = (O2Float) radicalInverseBase2(i);
        self->samplesWeight = MAX_SAMPLES / numberOfSamples;
    }
}

ONYX2D_STATIC void O2ApplyCoverageAndMaskToSpan_largb32f_PRE(O2argb32f *dst,
                                                             int icoverage,
                                                             O2Float *mask,
                                                             O2argb32f *src,
                                                             int length)
{
    int i;

    for (i = 0; i < length; i++) {
        O2argb32f r = src[i];
        O2argb32f d = dst[i];
        O2Float coverage = zeroToOneFromCoverage(icoverage);
        O2Float cov = mask[i] * coverage;

        dst[i] = O2argb32fAdd(O2argb32fMultiplyByFloat(r, cov),
                              O2argb32fMultiplyByFloat(d, (1.0f - cov)));
    }
}

ONYX2D_STATIC void O2ApplyCoverageToSpan_largb32f_PRE(O2argb32f *dst,
                                                      int icoverage,
                                                      O2argb32f *src,
                                                      int length)
{
    int i;
    O2Float coverage = zeroToOneFromCoverage(icoverage);

    for (i = 0; i < length; i++) {
        O2argb32f r = src[i];
        O2argb32f d = dst[i];

        dst[i] = O2argb32fAdd(O2argb32fMultiplyByFloat(r, coverage),
                              O2argb32fMultiplyByFloat(d, (1.0f - coverage)));
    }
}

/* Paint functions can selectively paint or not paint at all, e.g. gradients
 * with extend turned off, they do this by returning a negative chunk for a
 * pixels which aren't generated and positive chunk for pixels that are. We need
 * to make sure we cover the entire span so we loop until the span is complete.
 */
ONYX2D_STATIC_INLINE void O2RasterizeWriteCoverageSpan8888_Normal(
        O2Surface *surface, O2Surface *mask, O2Paint *paint, int x, int y,
        int coverage, int length, O2BlendSpan_argb8u blendFunction)
{
    O2argb8u *dst = __builtin_alloca(length * sizeof(O2argb8u));
    O2argb8u *direct = surface->_read_argb8u(surface, x, y, dst, length);

    if (direct != NULL)
        dst = direct;

    O2argb8u *src = __builtin_alloca(length * sizeof(O2argb8u));

    while (YES) {
        int chunk = O2PaintReadSpan_argb8u_PRE(paint, x, y, src, length);

        if (chunk < 0) // skip
            chunk = -chunk;
        else {
            O2argb8u_sover_by_coverage(src, dst, coverage, chunk);
            // FIXME: doesnt handle mask if present

            if (direct == NULL) {
                // write result to the destination surface
                O2SurfaceWriteSpan_argb8u_PRE(surface, x, y, dst, chunk);
            }
        }
        length -= chunk;
        if (length == 0)
            break;

        x += chunk;
        src += chunk;
        dst += chunk;
    }
}

ONYX2D_STATIC_INLINE void O2RasterizeWriteCoverageSpan8888_Copy(
        O2Surface *surface, O2Surface *mask, O2Paint *paint, int x, int y,
        int coverage, int length, O2BlendSpan_argb8u blendFunction)
{
    O2argb8u *dst = __builtin_alloca(length * sizeof(O2argb8u));
    O2argb8u *direct = surface->_read_argb8u(surface, x, y, dst, length);

    if (direct != NULL)
        dst = direct;

    O2argb8u *src = __builtin_alloca(length * sizeof(O2argb8u));

    while (YES) {
        int chunk = O2PaintReadSpan_argb8u_PRE(paint, x, y, src, length);

        if (chunk < 0) // skip
            chunk = -chunk;
        else {
            O2argb8u_copy_by_coverage(src, dst, coverage, chunk);
            // FIXME: doesnt handle mask if present

            if (direct == NULL) {
                // write result to the destination surface
                O2SurfaceWriteSpan_argb8u_PRE(surface, x, y, dst, chunk);
            }
        }

        length -= chunk;
        if (length == 0)
            break;

        x += chunk;
        src += chunk;
        dst += chunk;
    }
}

ONYX2D_STATIC_INLINE void
O2RasterizeWriteCoverageSpan8888(O2Surface *surface, O2Surface *mask,
                                 O2Paint *paint, int x, int y, int coverage,
                                 int length, O2BlendSpan_argb8u blendFunction)
{
    O2argb8u *dst = __builtin_alloca(length * sizeof(O2argb8u));
    O2argb8u *direct = surface->_read_argb8u(surface, x, y, dst, length);

    if (direct != NULL)
        dst = direct;

    O2argb8u *src = __builtin_alloca(length * sizeof(O2argb8u));

    while (YES) {
        int chunk = O2PaintReadSpan_argb8u_PRE(paint, x, y, src, length);

        if (chunk < 0) // skip
            chunk = -chunk;
        else {
            blendFunction(src, dst, chunk);

            // apply masking
            if (mask == NULL)
                O2ApplyCoverageToSpan_largb8u_PRE(dst, coverage, src, chunk);
            else {
                uint8_t maskSpan[chunk];

                O2Image_read_a8u(mask, x, y, maskSpan, chunk);
                O2ApplyCoverageAndMaskToSpan_largb8u_PRE(dst, coverage,
                                                         maskSpan, src, chunk);
            }

            if (direct == NULL) {
                // write result to the destination surface
                O2SurfaceWriteSpan_argb8u_PRE(surface, x, y, dst, chunk);
            }
        }

        length -= chunk;
        if (length == 0)
            break;

        x += chunk;
        src += chunk;
        dst += chunk;
    }
}

ONYX2D_STATIC_INLINE void
O2RasterizeWriteCoverageSpanffff(O2Surface *surface, O2Surface *mask,
                                 O2Paint *paint, int x, int y, int coverage,
                                 int length, O2BlendSpan_argb32f blendFunction)
{
    O2argb32f *dst = __builtin_alloca(length * sizeof(O2argb32f));
    O2argb32f *direct = O2Image_read_argb32f(surface, x, y, dst, length);

    if (direct != NULL)
        dst = direct;

    O2argb32f *src = __builtin_alloca(length * sizeof(O2argb32f));

    while (YES) {
        int chunk = O2PaintReadSpan_largb32f_PRE(paint, x, y, src, length);

        if (chunk < 0) // skip
            chunk = -chunk;
        else {
            blendFunction(src, dst, chunk);

            // apply masking
            if (mask == NULL)
                O2ApplyCoverageToSpan_largb32f_PRE(dst, coverage, src, chunk);
            else {
                O2Float maskSpan[length];

                O2ImageReadSpan_Af_MASK(mask, x, y, maskSpan, chunk);
                O2ApplyCoverageAndMaskToSpan_largb32f_PRE(dst, coverage,
                                                          maskSpan, src, chunk);
            }

            if (direct == NULL) {
                // write result to the destination surface
                O2SurfaceWriteSpan_largb32f_PRE(surface, x, y, dst, chunk);
            }
        }

        length -= chunk;
        if (length == 0)
            break;

        x += chunk;
        src += chunk;
        dst += chunk;
    }
}

ONYX2D_STATIC_INLINE void sortEdgesByMinY(Edge **edges, int count, Edge **B) {
    int h, i, j, k, l, m, n = count;
    Edge *A;

    for (h = 1; h < n; h += h) {
        for (m = n - 1 - h; m >= 0; m -= h + h) {
            l = m - h + 1;
            if (l < 0)
                l = 0;

            for (i = 0, j = l; j <= m; i++, j++)
                B[i] = edges[j];

            for (i = 0, k = l; k < j && j <= m + h; k++) {
                A = edges[j];
                if (A->v0.y > B[i]->v0.y)
                    edges[k] = B[i++];
                else {
                    edges[k] = A;
                    j++;
                }
            }

            while (k < j)
                edges[k++] = B[i++];
        }
    }
}

// The column of an edge's leftmost point on a scanline, at least the viewport's left edge. Coordinates beyond int's
// range stop at a column right of every surface, so the edge is skipped there instead of overflowing to a column
// left of the winding buffer.
ONYX2D_STATIC_INLINE int edgeMinX(O2Float minx, int vpx) {
    if (!(minx > vpx))
        return vpx;
    return minx < INT_MAX / 2 ? (int) minx : INT_MAX / 2;
}

ONYX2D_STATIC_INLINE void initEdgeForAET(O2Context_builtin *self, Edge *edge,
                                         int scany)
{
    // compute edge min and max x-coordinates for this scanline

    O2Point vd = Vector2Subtract(edge->v1, edge->v0);
    O2Float wl = 1.0f / vd.y;
    edge->vdxwl = vd.x * wl;

    if (edge->v0.x < edge->v1.x) {
        edge->isVertical = 0;
        edge->bminx = edge->v0.x;
        edge->bmaxx = edge->v1.x;
    } else {
        edge->isVertical = (edge->v0.x == edge->v1.x) ? 1 : 0;
        edge->bminx = edge->v1.x;
        edge->bmaxx = edge->v0.x;
    }

    edge->sxPre = edge->v0.x - (edge->v0.y * edge->vdxwl);
    edge->exPre = edge->sxPre;
    edge->sxPre += (scany - 1) * edge->vdxwl;
    edge->exPre += (scany + 1) * edge->vdxwl;

    O2Float autosx = RI_CLAMP(edge->sxPre, edge->bminx, edge->bmaxx);
    O2Float autoex = RI_CLAMP(edge->exPre, edge->bminx, edge->bmaxx);
    O2Float minx = RI_MIN(autosx, autoex);

    edge->minx = edgeMinX(minx, self->_vpx);
    edge->samples = NSZoneMalloc(NULL, sizeof(O2Float) * self->numSamples);

    O2Float *pre = edge->samples;
    int i, numberOfSamples = self->numSamples;
    O2Float sampleY = self->samplesInitialY;
    O2Float deltaY = self->samplesDeltaY;
    O2Float *samplesX = self->samplesX;

    O2Float normalX = edge->v0.y - edge->v1.y;
    O2Float normalY = edge->v0.x - edge->v1.x;
    O2Float min = 0, max = 0;

    for (i = 0; i < numberOfSamples; sampleY += deltaY, samplesX++, i++) {
        O2Float value = sampleY * normalY - *samplesX * normalX;

        *pre++ = value;

        if (i == 0)
            min = max = value;
        else {
            min = MIN(min, value);
            max = MAX(max, value);
        }
    }
    edge->minSample = min;
    edge->maxSample = max;
}

ONYX2D_STATIC_INLINE void incrementEdgeForAET(Edge *edge, int vpx) {
    edge->sxPre += edge->vdxwl;
    edge->exPre += edge->vdxwl;

    O2Float autosx = RI_CLAMP(edge->sxPre, edge->bminx, edge->bmaxx);
    O2Float autoex = RI_CLAMP(edge->exPre, edge->bminx, edge->bmaxx);
    O2Float minx = RI_MIN(autosx, autoex);

    edge->minx = edgeMinX(minx, vpx);
}

ONYX2D_STATIC_INLINE void removeEdgeFromAET(Edge *edge) {
    NSZoneFree(NULL, edge->samples);
}

typedef struct CoverageNode {
    struct CoverageNode *next;
    int scanx;
    int coverage;
    int length;
} CoverageNode;

void O2DContextFillEdgesOnSurface(O2Context_builtin *self, O2Surface *surface,
                                  O2Image *mask, O2Paint *paint,
                                  int fillRuleMask)
{
    int edgeCount = self->_edgeCount;
    Edge **edges = self->_edges;

    CoverageNode *freeCoverage = NULL;
    CoverageNode *currentCoverage = NULL;

    // The shortcuts for the usual blend modes paint a whole span with one
    // coverage; with a mask clipping the context the span is blended pixel by
    // pixel.
    void (*writeCoverage)() = self->_writeCoverageFunction;
    void (*blendFunction)() = self->_blendFunction;
    if (mask != nil && self->_writeCoverage_argb8u_PRE != NULL &&
        self->_blend_argb8u_PRE != NULL)
    {
        writeCoverage = O2RasterizeWriteCoverageSpan8888;
        blendFunction = self->_blend_argb8u_PRE;
    }

    sortEdgesByMinY(edges, edgeCount, self->_sortCache);

    int ylimit = self->_vpy + self->_vpheight;
    int xlimit = self->_vpx + self->_vpwidth;
    int firstY = self->_vpy;

    // Only the rows and columns the edges reach can change. Scanning the whole
    // viewport made the time to fill a small path grow with the size of the
    // surface: the edges that cover part of a row add their winding to every
    // pixel to the right of them up to the viewport's edge.
    if (edgeCount > 0) {
        O2Float minY = edges[0]->v0.y, maxY = edges[0]->v1.y, minX = INFINITY, maxX = -INFINITY;
        int i;

        for (i = 0; i < edgeCount; i++) {
            minY = MIN(minY, MIN(edges[i]->v0.y, edges[i]->v1.y));
            maxY = MAX(maxY, MAX(edges[i]->v0.y, edges[i]->v1.y));
            minX = MIN(minX, MIN(edges[i]->v0.x, edges[i]->v1.x));
            maxX = MAX(maxX, MAX(edges[i]->v0.x, edges[i]->v1.x));
        }
        // Bounds outside the viewport stay at its edges: converting them could overflow int.
        if (minY > firstY)
            firstY = minY < ylimit ? (int) floor(minY) : ylimit;
        if (maxY + 1 < ylimit)
            ylimit = MAX(firstY, (int) ceil(maxY) + 1);
        // one pixel more than the rightmost vertex for the pixel it lies in
        if (maxX + 2 < xlimit)
            xlimit = MAX(self->_vpx, (int) ceil(maxX) + 2);

        // No pixel left of every edge has any winding.
        int firstX = self->_vpx;
        if (minX - 1 > firstX)
            firstX = minX - 1 < xlimit ? (int) floor(minX) - 1 : xlimit;
        O2ContextBuiltinAddDamage(self, O2RectMake(firstX, firstY, xlimit - firstX, ylimit - firstY));
    }

    Edge *activeRoot = NULL;
    int nextAvailableEdge = 0;

    int scany;

    int numberOfSamples = self->numSamples;
    int shiftNumberOfSamples = self->sampleSizeShift;

    // One winding per sample of each column, zero between fills, allocated for the samples in
    // use: all MAX_SAMPLES of every column took megabytes to clear for each new context.
    // +1 is so we can modify the the next winding value without a bounds check
    size_t windingLength = ((size_t) O2ImageGetWidth(self->_surface) << shiftNumberOfSamples) + 1;
    if (self->_windingLength < windingLength) {
        free(self->_winding);
        self->_winding = calloc(windingLength, sizeof(int));
        self->_windingLength = self->_winding != NULL ? windingLength : 0;
        if (self->_winding == NULL)
            return;
    }
    int *winding = self->_winding;
    int totalActiveEdges = 0;
    int totalActiveVerticalEdgesFullCoverage = 0;

    for (scany = firstY; scany < ylimit; scany++) {
        Edge *edge, *previous = NULL;
        int unchangedActiveEdges = 1;

        // increment and remove edges out of range
        for (edge = activeRoot; edge != NULL; edge = edge->next) {
            if (edge->v1.y > scany) {
                incrementEdgeForAET(edge, self->_vpx);
                previous = edge;

                if (edge->isVertical) {
                    if (edge->v0.y < scany && edge->v1.y >= (scany + 1)) {
                        if (!edge->isFullCoverage) {
                            edge->isFullCoverage = 1;
                            unchangedActiveEdges = 0;
                            totalActiveVerticalEdgesFullCoverage++;
                        }
                    } else {
                        if (edge->isFullCoverage) {
                            edge->isFullCoverage = 0;
                            unchangedActiveEdges = 0;
                            totalActiveVerticalEdgesFullCoverage--;
                        }
                    }
                }
            } else {
                unchangedActiveEdges = 0;

                totalActiveEdges--;
                if (edge->isVertical && edge->isFullCoverage)
                    totalActiveVerticalEdgesFullCoverage--;

                removeEdgeFromAET(edge);
                if (previous == NULL)
                    activeRoot = edge->next;
                else
                    previous->next = edge->next;
            }
        }

        // load more available edges
        for (; nextAvailableEdge < edgeCount; nextAvailableEdge++) {
            edge = edges[nextAvailableEdge];

            if (edge->v0.y >= (scany + 1))
                break;

            unchangedActiveEdges = 0;
            edge->next = activeRoot;
            activeRoot = edge;
            initEdgeForAET(self, edge, scany);
            totalActiveEdges++;

            if (edge->isVertical) {
                if (edge->v0.y < scany && edge->v1.y >= (scany + 1)) {
                    edge->isFullCoverage = 1;
                    totalActiveVerticalEdgesFullCoverage++;
                } else {
                    edge->isFullCoverage = 0;
                }
            }
        }

        if (unchangedActiveEdges) {
            if (activeRoot == NULL && nextAvailableEdge == edgeCount)
                break;

            if (totalActiveVerticalEdgesFullCoverage == totalActiveEdges) {
                CoverageNode *node;

                for (node = currentCoverage; node != NULL; node = node->next) {
#if 0
       if(node->scanx<self->_vpx || node->scanx+node->length>xlimit || scany>=ylimit || scany<self->_vpy){
        NSLog(@"drawing out of viewport, node %d %d %d",node->scanx,scany,node->length);
        NSLog(@"viewport=%d %d %d %d",self->_vpx,self->_vpy,self->_vpwidth,self->_vpheight);
        NSLog(@"xlimit=%d,ylimit=%d",xlimit,ylimit);
        }
#endif
                    writeCoverage(surface, mask, paint, node->scanx, scany,
                                  node->coverage, node->length,
                                  blendFunction);
                }
                continue;
            }
        }

        int minx = xlimit, maxx = 0;
        int *increase = self->_increase;

        for (edge = activeRoot; edge != NULL; edge = edge->next) {
            if (edge->minx >= xlimit) {
                maxx = MAX(maxx, xlimit);
                continue;
            }

            O2Float deltaY = self->samplesDeltaY;
            O2Float scanFloatY = scany + self->samplesInitialY;
            O2Float v0y = edge->v0.y;
            O2Float v1y = edge->v1.y;

            int belowY = 0;
            int aboveY;

            for (; scanFloatY < v0y && belowY < numberOfSamples;
                 scanFloatY += deltaY)
                belowY++;

            if (scany + 1 < v1y)
                aboveY = numberOfSamples;
            else {
                aboveY = belowY;
                for (; scanFloatY < v1y && aboveY < numberOfSamples;
                     scanFloatY += deltaY)
                    aboveY++;
            }

            // it is possible for the edge to be inside the scanline a tiny bit
            // and below/above first/last sample, skip it
            if (aboveY - belowY == 0)
                continue;

            int direction = edge->direction;
            int scanx = edge->minx;

            minx = MIN(minx, scanx);

            O2Float normalX = edge->v0.y - edge->v1.y;
            O2Float normalY = edge->v0.x - edge->v1.x;
            O2Float pcxnormal = (scanx - edge->v0.x) * normalX -
                                (scany - edge->v0.y) * normalY;

            int *windptr = winding + (scanx << shiftNumberOfSamples);

            O2Float *pre = edge->samples;

            for (;; pcxnormal += normalX, windptr += numberOfSamples) {
                /*
                  Some edges do have pcxnormal>edge->maxSample when the normalX
                  is less than zero we should be able to eliminate that
                  condition prior to the loop to avoid an iteration.

                  For now they just end up in the general loop
                 */

                if (increase[scanx] == INT_MAX)
                    increase[scanx] = 0;

                if (pcxnormal <= edge->minSample) {
                    windptr[belowY] += direction;

                    if (aboveY != numberOfSamples)
                        windptr[aboveY] -= direction;
                    else if (belowY == 0) {
                        increase[scanx] += direction;
                        break;
                    }
                } else {
                    int idx = belowY;

                    while (idx < aboveY) {
                        if (pcxnormal <= pre[idx]) {
                            windptr[idx] += direction;
                            windptr[idx + 1] -= direction;
                        }

                        idx++;
                    }

                    if (aboveY == numberOfSamples) {
                        // if we overwrote past the last value, undo it, this is
                        // cheaper than not writing it
                        if (pcxnormal <= pre[idx - 1])
                            windptr[idx] += direction;
                    }
                }

                scanx++;
                if (scanx == xlimit)
                    break;
            }

            maxx = MAX(maxx, scanx);
        }
        minx = MAX(self->_vpx, minx);
        maxx = MIN(xlimit, maxx + 1);

        int *maxAdvance = increase + maxx;

        increase += minx;
        for (; increase < maxAdvance; increase++)
            if (*increase != INT_MAX) {
                break;
            }

        int accum = 0;

        int *windptr = winding +
                       ((increase - self->_increase) << shiftNumberOfSamples);
        int *windend = windptr + numberOfSamples;

        CoverageNode *node;
        for (node = currentCoverage; node != NULL;) {
            CoverageNode *next = node->next;
            node->next = freeCoverage;
            freeCoverage = node;
            node = next;
        }
        currentCoverage = NULL;

        for (; increase < maxAdvance;) {
            int total = accum;
            int coverage = 0;

            if (fillRuleMask == 1) {
                do {
                    total += *windptr;

                    coverage += (total & 0x01);

                    *windptr++ = 0;
                } while (windptr < windend);
            } else {
                do {
                    total += *windptr;

                    coverage += total ? 1 : 0;

                    *windptr++ = 0;
                } while (windptr < windend);
            }

            int *advance = increase + 1;
            for (; advance < maxAdvance; advance++)
                if (*advance != INT_MAX) {
                    break;
                }

            if (coverage > 0) {

                if (self->alias)
                    coverage = 256;
                else
                    coverage *= self->samplesWeight;

                int scanx = increase - self->_increase;

                CoverageNode *node;

                if (freeCoverage == NULL)
                    node = NSZoneMalloc(NULL, sizeof(CoverageNode));
                else {
                    node = freeCoverage;
                    freeCoverage = freeCoverage->next;
                }
                node->next = currentCoverage;
                currentCoverage = node;
                node->scanx = scanx;
                node->coverage = coverage;
                node->length = (advance - increase);
            }

            windend += (advance - increase) << shiftNumberOfSamples;
            windptr = windend - numberOfSamples;

            accum += *increase;
            *increase = INT_MAX;
            increase = advance;
        }

        for (node = currentCoverage; node != NULL; node = node->next) {
#if 0
#warning viewport assert enabled
       if(node->scanx<self->_vpx || node->scanx+node->length>xlimit || scany>=ylimit || scany<self->_vpy){
        NSLog(@"drawing out of viewport, node %d %d %d",node->scanx,scany,node->length);
        NSLog(@"viewport=%d %d %d %d",self->_vpx,self->_vpy,self->_vpwidth,self->_vpheight);
        NSLog(@"xlimit=%d,ylimit=%d",xlimit,ylimit);
        }
#endif
            writeCoverage(surface, mask, paint, node->scanx, scany,
                          node->coverage, node->length, blendFunction);
        }
    }

    for (; activeRoot != NULL; activeRoot = activeRoot->next)
        removeEdgeFromAET(activeRoot);

    CoverageNode *node, *next;
    for (node = freeCoverage; node != NULL; node = next) {
        next = node->next;
        NSZoneFree(NULL, node);
    }
    for (node = currentCoverage; node != NULL; node = next) {
        next = node->next;
        NSZoneFree(NULL, node);
    }
}

O2Rect O2ContextBuiltinTakeDamage(O2Context_builtin *self) {
    O2Rect damage = self->_damage;

    self->_damage = O2RectZero;
    return damage;
}

void O2ContextBuiltinAddDamage(O2Context_builtin *self, O2Rect rect) {
    O2Rect damage = self->_damage;

    if (!(rect.size.width > 0 && rect.size.height > 0))
        return;
    if (!(damage.size.width > 0 && damage.size.height > 0)) {
        self->_damage = rect;
        return;
    }
    O2Float minX = MIN(damage.origin.x, rect.origin.x), minY = MIN(damage.origin.y, rect.origin.y);
    O2Float maxX = MAX(damage.origin.x + damage.size.width, rect.origin.x + rect.size.width);
    O2Float maxY = MAX(damage.origin.y + damage.size.height, rect.origin.y + rect.size.height);
    self->_damage = O2RectMake(minX, minY, maxX - minX, maxY - minY);
}

void O2DContextClipAndFillEdges(O2Context_builtin *self, int fillRuleMask) {
    O2Image *mask = self->_clipMask;
    O2Surface *surface;

    if ([self->_layerStack count] > 0)
        surface = O2LayerGetSurface([self->_layerStack lastObject]);
    else
        surface = self->_surface;

    O2DContextFillEdgesOnSurface(self, surface, mask, self->_paint,
                                 fillRuleMask);
}

void O2ContextSetupPaintAndBlendMode(O2Context_builtin *self, O2PaintRef paint,
                                     O2BlendMode blendMode)
{
    RI_ASSERT(blendMode >= kO2BlendModeNormal &&
              blendMode <= kO2BlendModePlusLighter);

    self->_blend_argb8u_PRE = NULL;
    self->_writeCoverage_argb8u_PRE = NULL;

    O2GState *gState = O2ContextCurrentGState(self);
    if (gState != nil && gState->_alpha != 1 && paint != nil &&
        ![paint isKindOfClass: [O2Paint_image class]]) {
        O2Paint *adjusted =
                [[O2Paint_globalAlpha alloc] initWithPaint: paint
                                                     alpha: gState->_alpha];
        O2ContextSetPaint(self, adjusted);
        O2PaintRelease(adjusted);
    } else {
        O2ContextSetPaint(self, paint);
    }

    if (O2PaintIsOpaque(self->_paint) && (blendMode == kO2BlendModeNormal))
        blendMode = kO2BlendModeCopy;

    switch (blendMode) {

    case kO2BlendModeNormal:
        self->_blend_argb8u_PRE = O2BlendSpanNormal_8888;
        self->_blend_argb32f_PRE = O2BlendSpanNormal_ffff;
        self->_writeCoverage_argb8u_PRE =
                O2RasterizeWriteCoverageSpan8888_Normal;
        break;

    case kO2BlendModeMultiply:
        self->_blend_argb32f_PRE = O2BlendSpanMultiply_ffff;
        break;

    case kO2BlendModeScreen:
        self->_blend_argb32f_PRE = O2BlendSpanScreen_ffff;
        break;

    case kO2BlendModeOverlay:
        self->_blend_argb32f_PRE = O2BlendSpanOverlay_ffff;
        break;

    case kO2BlendModeDarken:
        self->_blend_argb32f_PRE = O2BlendSpanDarken_ffff;
        break;

    case kO2BlendModeLighten:
        self->_blend_argb32f_PRE = O2BlendSpanLighten_ffff;
        break;

    case kO2BlendModeColorDodge:
        self->_blend_argb32f_PRE = O2BlendSpanColorDodge_ffff;
        break;

    case kO2BlendModeColorBurn:
        self->_blend_argb32f_PRE = O2BlendSpanColorBurn_ffff;
        break;

    case kO2BlendModeHardLight:
        self->_blend_argb32f_PRE = O2BlendSpanHardLight_ffff;
        break;

    case kO2BlendModeSoftLight:
        self->_blend_argb32f_PRE = O2BlendSpanSoftLight_ffff;
        break;

    case kO2BlendModeDifference:
        self->_blend_argb32f_PRE = O2BlendSpanDifference_ffff;
        break;

    case kO2BlendModeExclusion:
        self->_blend_argb32f_PRE = O2BlendSpanExclusion_ffff;
        break;

    case kO2BlendModeHue:
        self->_blend_argb32f_PRE = O2BlendSpanHue_ffff;
        break;

    case kO2BlendModeSaturation:
        self->_blend_argb32f_PRE = O2BlendSpanSaturation_ffff;
        break;

    case kO2BlendModeColor:
        self->_blend_argb32f_PRE = O2BlendSpanColor_ffff;
        break;

    case kO2BlendModeLuminosity:
        self->_blend_argb32f_PRE = O2BlendSpanLuminosity_ffff;
        break;

    case kO2BlendModeClear:
        self->_blend_argb8u_PRE = O2BlendSpanClear_8888;
        self->_blend_argb32f_PRE = O2BlendSpanClear_ffff;
        break;

    case kO2BlendModeCopy:
        self->_blend_argb8u_PRE = O2BlendSpanCopy_8888;
        self->_blend_argb32f_PRE = O2BlendSpanCopy_ffff;
        self->_writeCoverage_argb8u_PRE = O2RasterizeWriteCoverageSpan8888_Copy;
        break;

    case kO2BlendModeSourceIn:
        self->_blend_argb8u_PRE = O2BlendSpanSourceIn_8888;
        self->_blend_argb32f_PRE = O2BlendSpanSourceIn_ffff;
        break;

    case kO2BlendModeSourceOut:
        self->_blend_argb32f_PRE = O2BlendSpanSourceOut_ffff;
        break;

    case kO2BlendModeSourceAtop:
        self->_blend_argb32f_PRE = O2BlendSpanSourceAtop_ffff;
        break;

    case kO2BlendModeDestinationOver:
        self->_blend_argb8u_PRE = O2BlendSpanDestinationOver_8888;
        self->_blend_argb32f_PRE = O2BlendSpanDestinationOver_ffff;
        break;

    case kO2BlendModeDestinationIn:
        self->_blend_argb32f_PRE = O2BlendSpanDestinationIn_ffff;
        break;

    case kO2BlendModeDestinationOut:
        self->_blend_argb32f_PRE = O2BlendSpanDestinationOut_ffff;
        break;

    case kO2BlendModeDestinationAtop:
        self->_blend_argb32f_PRE = O2BlendSpanDestinationAtop_ffff;
        break;

    case kO2BlendModeXOR:
        self->_blend_argb8u_PRE = O2BlendSpanXOR_8888;
        self->_blend_argb32f_PRE = O2BlendSpanXOR_ffff;
        break;

    case kO2BlendModePlusDarker:
        self->_blend_argb32f_PRE = O2BlendSpanPlusDarker_ffff;
        break;

    case kO2BlendModePlusLighter:
        self->_blend_argb8u_PRE = O2BlendSpanPlusLighter_8888;
        self->_blend_argb32f_PRE = O2BlendSpanPlusLighter_ffff;
        break;
    }

    if (self->_writeCoverage_argb8u_PRE != NULL) {
        self->_blendFunction = NULL;
        self->_writeCoverageFunction = self->_writeCoverage_argb8u_PRE;
    } else {
        if (self->_blend_argb8u_PRE != NULL) {
            self->_blendFunction = self->_blend_argb8u_PRE;
            self->_writeCoverageFunction = O2RasterizeWriteCoverageSpan8888;
        } else {
            self->_blendFunction = self->_blend_argb32f_PRE;
            self->_writeCoverageFunction = O2RasterizeWriteCoverageSpanffff;
        }
    }
}

void O2ContextSetPaint(O2Context_builtin *self, O2PaintRef paint) {
    paint = O2PaintRetain(paint);
    O2PaintRelease(self->_paint);
    self->_paint = paint;
}

@end

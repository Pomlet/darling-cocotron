/*------------------------------------------------------------------------
 *
 * Derivative of the OpenVG 1.0.1 Reference Implementation
 * -------------------------------------
 *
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
 *
 *-------------------------------------------------------------------*/

#import <Onyx2D/O2BitmapContext.h>
#import <Onyx2D/O2Paint.h>
#import <Onyx2D/O2Surface.h>
#import <Onyx2D/VGmath.h>

#ifdef __cplusplus
extern "C" {
#endif

@class O2Paint;

typedef enum {
    // These are winding masks, do not change value
    VG_EVEN_ODD = 1,
    VG_NON_ZERO = -1
} VGFillRuleMask;

typedef struct Edge {
    O2Point v0;
    O2Point v1;
    int direction;
    // These are init/modified during AET processing, should be broken out to
    // save memory
    struct Edge *next;
    int isVertical;
    int isFullCoverage;
    O2Float vdxwl;
    O2Float sxPre;
    O2Float exPre;
    O2Float bminx;
    O2Float bmaxx;
    int minx;
    O2Float *samples;
    O2Float minSample;
    O2Float maxSample;
} Edge;

typedef void (*O2BlendSpan_argb8u)(O2argb8u *src, O2argb8u *dst, int length);
typedef void (*O2BlendSpan_argb32f)(O2argb32f *src, O2argb32f *dst, int length);
typedef void (*O2WriteCoverage_argb8u)(O2Surface *surface, O2Surface *mask,
                                       O2Paint *paint, int x, int y,
                                       int coverage, int length,
                                       O2BlendSpan_argb8u blendFunction);

@class O2Surface, O2Context_builtin;

// What realizing clip phases into the clip mask and the
// viewport depends on besides the phases.
typedef struct {
    size_t width;
    size_t height;
    BOOL shouldAntialias;
    int antialiasingQuality;
    O2InterpolationQuality interpolationQuality;
} O2ClipRealization;

// The device pixels a clip mask may keep; it is zero outside them.
typedef struct {
    long x0, y0, x1, y1;
} O2ClipMaskBounds;

// A clip realized earlier, kept so that restoring a
// state with a masked clip need not rasterize it again.
typedef struct {
    NSArray *phases;
    O2Surface *mask;
    O2ClipMaskBounds maskBounds;
    int vpx, vpy, vpwidth, vpheight;
    O2ClipRealization realization;
} O2SavedClip;

@interface O2Context_builtin : O2BitmapContext {

    O2Paint *_paint;
    // Coverage (8-bit gray, one byte per device pixel) left by clipping to masks;
    // nil while no mask clips the context.
    O2Surface *_clipMask;
    O2ClipMaskBounds _clipMaskBounds;
    // The clip phases _clipMask and the viewport were
    // last realized from, and under what; nil when they must be realized
    // again.
    NSArray *_realizedClipPhases;
    O2ClipRealization _realizedClip;
    O2SavedClip *_savedClips;
    unsigned _savedClipCount;

    O2BlendSpan_argb8u _blend_argb8u_PRE;
    O2BlendSpan_argb32f _blend_argb32f_PRE;
    O2WriteCoverage_argb8u _writeCoverage_argb8u_PRE;
    void (*_blendFunction)();
    void (*_writeCoverageFunction)();

    int _vpx, _vpy, _vpwidth, _vpheight;

    int _edgeCount;
    int _edgeCapacity;
    Edge **_edges;
    Edge **_sortCache;

    int *_winding;
    size_t _windingLength;
    int *_increase;

    int sampleSizeShift;
    int numSamples;
    int samplesWeight;
    O2Float *samplesX;
    O2Float samplesInitialY;
    O2Float samplesDeltaY;
    int alias;

    // See O2ContextBuiltinTakeDamage.
    O2Rect _damage;

    // A finished transparency layer, cleared, for the next one of the same size.
    O2LayerRef _spareLayer;
}

- (void) setWidth: (size_t) width
                          height: (size_t) height
        reallocateOnlyIfRequired: (BOOL) roir;

void O2RasterizerDealloc(O2Context_builtin *self);
void O2RasterizerSetViewport(O2Context_builtin *self, int x, int y, int vpwidth,
                             int vpheight);
void O2RasterizerClear(O2Context_builtin *self);
void O2DContextAddEdge(O2Context_builtin *self, const O2Point v0,
                       const O2Point v1);
void O2RasterizerSetShouldAntialias(O2Context_builtin *self, BOOL antialias,
                                    int quality);
void O2RasterizerFill(O2Context_builtin *self, int fillRule);

void O2ContextSetupPaintAndBlendMode(O2Context_builtin *self, O2PaintRef paint,
                                     O2BlendMode blendMode);
void O2RasterizeSetMask(O2Context_builtin *self, O2Surface *mask);
void O2ContextSetPaint(O2Context_builtin *self, O2Paint *paint);

void O2ContextDeviceClipReset_builtin(O2Context_builtin *self);
void O2ContextDeviceClipToNonZeroPath_builtin(O2Context_builtin *self,
                                              O2Path *path);
void O2ContextDeviceClipToEvenOddPath_builtin(O2Context_builtin *self,
                                              O2Path *path);

void O2argb8u_sover_by_coverage(O2argb8u *src, O2argb8u *dst, unsigned coverage,
                                int length);

// The bounding box, in surface pixels, of what the context may have drawn since the
// last call, and empty when it drew nothing; a window presents just that. A new or resized surface is
// damaged whole.
O2Rect O2ContextBuiltinTakeDamage(O2Context_builtin *self);
void O2ContextBuiltinAddDamage(O2Context_builtin *self, O2Rect rect);

@end

#ifdef __cplusplus
}
#endif

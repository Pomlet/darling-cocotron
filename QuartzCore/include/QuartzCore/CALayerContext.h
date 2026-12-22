#import <CoreGraphics/CGContext.h>
#import <CoreGraphics/CGGeometry.h>
#import <Foundation/NSObject.h>
#import <OpenGL/OpenGL.h>
#import <CoreGraphics/CGSubWindow.h>

@class CARenderer, CALayer, CGLPixelSurface, NSTimer, NSMutableArray, NSNumber;
@class CALayerContext;

// The view a software layer context composites into. It is
// told when the tree needs drawing and calls -renderInContext:atTime: from its
// own display.
@protocol CALayerContextDisplayTarget <NSObject>
- (void) layerContextNeedsDisplay: (CALayerContext *) context;
@end

@interface CALayerContext : NSObject {
    CGRect _frame;
    CGLPixelFormatObj _pixelFormat;
    CGLContextObj _glContext;
    CALayer *_layer;
    CARenderer *_renderer;

    NSMutableArray *_deleteTextureIds;

    NSTimer *_timer;
    // When the timer last drew a frame, in CACurrentMediaTime().
    CFTimeInterval _lastFrameTime;
    CGSubWindow* _subwindow;
    // The drawable rendered into: the subwindow's own one, which this context
    // created and owns, or the parent window's, which the subwindow lends.
    void* _cglWindow;
    BOOL _ownsCglWindow;
    BOOL _renderRequested;
    BOOL _hidden;
    // The swap interval last set for the Metal layers in the tree, or -1.
    GLint _swapInterval;
    BOOL _renderInProgress;
    BOOL _software;
    // Weak.
    id _displayTarget;
    // What a software tree's target has to compose again (see -takeDamage:): all of it, or the
    // rect, in the root layer's coordinates, where layers left the tree or changed after a measure.
    BOOL _damageUnbounded;
    CGRect _pendingDamage;
    // The time the damage was measured at, which the next composition draws.
    CFTimeInterval _damageTime;
    BOOL _hasDamageTime;
}

@property(readonly) CGLContextObj glContext;
@property(readonly, getter=isSoftware) BOOL software;

- initWithFrame: (CGRect) rect;
// A context without a GL drawable or subwindow. The tree is
// drawn with CoreGraphics into the target's drawing, so it is composited with
// the window's other contents.
- initWithDisplayTarget: (id<CALayerContextDisplayTarget>) target;
// Draws the tree of a software context into context, as -[CALayer
// renderInContext:] does (the caller places the root), with the values the
// animations give at time.
- (void) renderInContext: (CGContextRef) context atTime: (CFTimeInterval) time;
// For a software tree: sets *damage to the part of the root layer's coordinates where the tree
// looks different from how it was composed last, and returns YES, or returns NO when all of it
// has to be composed again. The next -renderInContext:atTime: draws the tree as it was measured.
- (BOOL) takeDamage: (CGRect *) damage;

- (void) setFrame: (CGRect) value;
- (void) setLayer: (CALayer *) layer;
- (void) setHidden: (BOOL) hidden;
- (void) setSubwindow: (CGSubWindow*) subwindow;
// The native child window the tree is drawn into, and the root of that tree.
- (CGSubWindow*) subwindow;
- (CALayer*) layer;

- (void) invalidate;

- (void) render;

// Composites and presents now, for a caller on the main thread that is waiting for the
// drawables a pass hands back. Returns NO, doing nothing, off the main thread or while a
// pass is already running.
- (BOOL) renderPendingPresents;

- (void) startTimerIfNeeded;

- (void) deleteTextureId: (NSNumber *) textureId;

- (void) flush;

@end

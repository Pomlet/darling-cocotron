/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2009-2010 Markus Hitter <mah@jump-ing.de>
                 2020 Lubos Dolezel

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/NSApplication.h>
#import <AppKit/NSViewController-Private.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSCursorRect.h>
#import <AppKit/NSDragging.h>
#import <AppKit/NSDraggingManager.h>

#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuView.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSPrintInfo.h>
#import <AppKit/NSPrintOperation.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSText.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSTextStorage.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSTrackingArea.h>
#import <AppKit/NSAnimatorProxy.h>
#import <AppKit/NSView.h>
#import <AppKit/NSScreen.h>
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSViewBackingLayer.h>
#import <AppKit/NSWindow-Private.h>
#import <AppKit/NSDocument.h>
#import <AppKit/NSWindowController.h>
#import <CoreGraphics/CGWindowPrivate.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Onyx2D/O2Context.h>
#import <Onyx2D/O2Image.h>
#import <QuartzCore/CABase.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CATransaction.h>
#import <AppKit/NSLayoutAnchor.h>
#import <AppKit/NSOpenGLContext.h>
#import <QuartzCore/CADisplayLink.h>
#import <Foundation/NSHashTable.h>
#import <objc/message.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSLayoutGuide.h>
#import "NSLayoutConstraintInternal.h"
#import "NSViewIntrinsicSize.h"
#import "NSViewLayoutInternal.h"
#import <AppKit/NSTextInput.h>
#import <AppKit/NSTextInputClient.h>
#import <objc/runtime.h>
#import <AppKit/NSTouch.h>
#include <math.h>
#include <mach-o/dyld_priv.h>
#import "NSGestureRecognizer-Private.h"
#import "DarlingLayout.h"
#import "NSGraphics-Private.h"
#import <AppKit/NSToolTipWindow.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSAttributedString.h>

@class IBMetricsTable;

// Private to the print operation: whether a page of its PrintCore session is open
@interface NSPrintOperation (NSViewPrinting)
- (BOOL) _printCorePageIsOpen;
@end

NSString *const NSViewFrameDidChangeNotification =
        @"NSViewFrameDidChangeNotification";
NSString *const NSViewBoundsDidChangeNotification =
        @"NSViewBoundsDidChangeNotification";
NSString *const NSViewFocusDidChangeNotification =
        @"NSViewFocusDidChangeNotification";
const NSNotificationName NSViewGlobalFrameDidChangeNotification =
        @"NSViewGlobalFrameDidChangeNotification";
const NSNotificationName NSViewDidUpdateTrackingAreasNotification =
        @"NSViewDidUpdateTrackingAreasNotification";

const NSViewFullScreenModeOptionKey NSFullScreenModeApplicationPresentationOptions =
        @"NSFullScreenModeApplicationPresentationOptions";
const NSViewFullScreenModeOptionKey NSFullScreenModeAllScreens =
        @"NSFullScreenModeAllScreens";

@interface NSView (NSView_forward) <CALayerContextDisplayTarget>
- (CGAffineTransform) transformFromWindow;
- (CGAffineTransform) transformToWindow;
- (CGAffineTransform) transformToLayer;
- (void) _trackingAreasChanged;
- (void) _removeAreaWithTag: (NSInteger) tag;
- (void) _addLayerToSuperlayer;
- (void) _synchronizeSublayerOrder;
- (void) _updateLayerVisibility;
- (void) _removeLayerFromSuperlayer;
- (void) _createLayersInTreeIfNeeded;
- (void) _removeLayerBackedViewsFromTree;
- (void) _createLayerContextIfNeeded;
- (void) _drawContentOverUpdatedLayer;
@end

@interface NSOpenGLContext (ViewDrawable)
+ (void) _view: (NSView *) view movedToWindow: (NSWindow *) window;
+ (BOOL) _viewShowsDrawableBelowWindow: (NSView *) view;
+ (BOOL) _windowShowsDrawableBelow: (NSWindow *) window;
@end

@interface CALayer (NSViewUpdateLayerRendering)
- (void) _darlingRenderInContext: (CGContextRef) context
                     rootOpacity: (CGFloat) opacity
                 excludingLayers: (NSArray *) excludedLayers;
@end

static void retireLayerContext(NSView *self);

// A view's safe area layout guide. Layout reads its frame, the view's
// -safeAreaRect, and places nothing on it. Whether macOS lists it among -layoutGuides is not known;
// it is not listed here.
@interface _NSViewSafeAreaLayoutGuide : NSLayoutGuide {
    NSView *_safeAreaOwner; // not retained, cleared when the view goes away
}
- (void) _setSafeAreaOwner: (NSView *) view;
@end

@implementation _NSViewSafeAreaLayoutGuide

- (void) _setSafeAreaOwner: (NSView *) view {
    _safeAreaOwner = view;
}

- (NSView *) owningView {
    return _safeAreaOwner;
}

- (NSRect) frame {
    return _safeAreaOwner != nil ? [_safeAreaOwner safeAreaRect] : NSZeroRect;
}

- (void) setFrame: (NSRect) frame {
}

- (BOOL) _hasFixedLayoutFrame {
    return YES;
}

@end

@interface CADisplayLink (AppKitRefreshRate)
- (void)_setRefreshRateProvider:(double (^)(void))provider;
@end

@interface _NSViewDisplayLinkTarget : NSObject {
    NSHashTable *_view;
    id _target;
    SEL _selector;
}
- (instancetype)initWithView:(NSView *)view target:(id)target selector:(SEL)selector;
- (void)frame:(CADisplayLink *)link;
- (double)refreshRate;
@end

@implementation _NSViewDisplayLinkTarget
- (instancetype)initWithView:(NSView *)view target:(id)target selector:(SEL)selector {
    if (!(self = [super init])) return nil;
    if (!target || !selector || ![target respondsToSelector:selector]) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"A display link requires a target and selector"];
        return nil;
    }
    _view = [[NSHashTable weakObjectsHashTable] retain];
    [_view addObject:view];
    _target = [target retain];
    _selector = selector;
    return self;
}
- (void)frame:(CADisplayLink *)link {
    NSView *view = [_view anyObject];
    NSWindow *window = [view window];
    if (view && ![view isHiddenOrHasHiddenAncestor] && [window isVisible] &&
        ![window isMiniaturized] && [window screen])
        ((void (*)(id, SEL, id))objc_msgSend)(_target, _selector, link);
}
// The refresh rate of the screen the view's window is on (the main screen
// while it has none), in Hz.
- (double)refreshRate {
    // The provider runs while the link is scheduled, possibly right before the
    // caller drops its last reference to the view. Keep the autoreleased view
    // from outliving that release.
    @autoreleasepool {
        NSView *view = [_view anyObject];
        NSScreen *screen = [[view window] screen];
        if (screen == nil)
            screen = [NSScreen mainScreen];
        NSTimeInterval interval = [screen minimumRefreshInterval];
        return interval > 0 ? 1.0 / interval : 0;
    }
}
- (void)dealloc {
    [_view release];
    [_target release];
    [super dealloc];
}
@end

static void removeFromKeyViewLoop(NSView *self);

@implementation NSView

// A view that has an identifier and invalidated its restorable state is asked to encode it
// when the window's state is saved.
- (void) invalidateRestorableState {
    NS_EXTRA(NSView, self)->_restorableStateInvalidated = YES;
    [super invalidateRestorableState];
}

- (BOOL) _hasInvalidatedRestorableState {
    return NS_EXTRA(NSView, self)->_restorableStateInvalidated;
}

NS_EXTRA_SYNTHESIZE_COPY(NSView, identifier, _identifier, NSUserInterfaceItemIdentifier, identifier, setIdentifier:)
- (BOOL) translatesAutoresizingMaskIntoConstraints {
    return NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints;
}

- (void) setTranslatesAutoresizingMaskIntoConstraints: (BOOL) flag {
    if (NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints == flag)
        return;
    NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints = flag;
    // Translation drops the intrinsic size constraints at once; either change waits for a
    // constraint update. Evidence: macOS (Pomlet tests/appkit/IntrinsicSizeCache.m, 3640fa931).
    if (flag)
        [self _discardIntrinsicSizeConstraints];
    NS_EXTRA(NSView, self)->_needsUpdateConstraints = YES;
    layoutInputsChanged(self);
}
NS_EXTRA_SYNTHESIZE_RETAIN(NSView, appearance, _appearance, NSAppearance *, appearance, setAppearance:)
// Until the application sets it, the property is YES for programs linked
// against SDK 10.15 or later and NO for older ones (the NSView.h documentation
// of the NSOpenGLSurfaceResolution category). A program's SDK version is what
// dyld reports for its executable.
- (BOOL) wantsBestResolutionOpenGLSurface {
    if (NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurfaceSet)
        return NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurface;
    return dyld_get_program_sdk_version() >= DYLD_MACOSX_VERSION_10_15;
}

- (void) setWantsBestResolutionOpenGLSurface: (BOOL) value {
    NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurface = value;
    NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurfaceSet = YES;
}

static BOOL NSViewLayersEnabled = YES;
static BOOL NSShowAllViews = NO;

+ (void) initialize {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    //NSViewLayersEnabled = [defaults boolForKey: @"NSViewLayersEnabled"];
    NSShowAllViews = [defaults boolForKey: @"NSShowAllViews"];
}

+ (BOOL) requiresConstraintBasedLayout {
    return NO;
}

- (NSColor *) _borderColorForNSShowAllViews {
    return [NSColor orangeColor];
}

+ (NSView *) focusView {
    return [NSCurrentFocusStack() lastObject];
}

+ (NSMenu *) defaultMenu {
    return nil;
}

+ (NSFocusRingType) defaultFocusRingType {
    return NSFocusRingTypeExterior;
}

typedef struct __VFlags {
#ifdef __BIG_ENDIAN__
    unsigned int rotatedFromBase : 1;
    unsigned int rotatedOrScaledFromBase : 1;
    unsigned int autosizing : 6;
    unsigned int autoresizeSubviews : 1;
    unsigned int wantsGState : 1;
    unsigned int needsDisplay : 1;
    unsigned int validGState : 1;
    unsigned int newGState : 1;
    unsigned int noVerticalAutosizing : 1;
    unsigned int frameChangeNotesSuspended : 1;
    unsigned int needsFrameChangeNote : 1;
    unsigned int focusChangeNotesSuspended : 1;
    unsigned int boundsChangeNotesSuspended : 1;
    unsigned int needsBoundsChangeNote : 1;
    unsigned int removingWithoutInvalidation : 1;
    unsigned int interfaceStyle0 : 1;
    unsigned int needsDisplayForBounds : 1;
    unsigned int specialArchiving : 1;
    unsigned int interfaceStyle1 : 1;
    unsigned int retainCount : 6;
    unsigned int retainCountOverMax : 1;
    unsigned int aboutToResize : 1;
#else
    unsigned int aboutToResize : 1;
    unsigned int retainCountOverMax : 1;
    unsigned int retainCount : 6;
    unsigned int interfaceStyle1 : 1;
    unsigned int specialArchiving : 1;
    unsigned int needsDisplayForBounds : 1;
    unsigned int interfaceStyle0 : 1;
    unsigned int removingWithoutInvalidation : 1;
    unsigned int needsBoundsChangeNote : 1;
    unsigned int boundsChangeNotesSuspended : 1;
    unsigned int focusChangeNotesSuspended : 1;
    unsigned int needsFrameChangeNote : 1;
    unsigned int frameChangeNotesSuspended : 1;
    unsigned int noVerticalAutosizing : 1;
    unsigned int newGState : 1;
    unsigned int validGState : 1;
    unsigned int needsDisplay : 1;
    unsigned int wantsGState : 1;
    unsigned int autoresizeSubviews : 1;
    unsigned int autosizing : 6;
    unsigned int rotatedOrScaledFromBase : 1;
    unsigned int rotatedFromBase : 1;
#endif
} _VFlags;

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    if (coder.allowsKeyedCoding) {
        unsigned vFlags = 0;
        vFlags |= NS_EXTRA(NSView, self)->_autoresizingMask & 0x3f;
        vFlags |= NS_EXTRA(NSView, self)->_autoresizesSubviews ? 0x100 : 0;
        vFlags |= NS_EXTRA(NSView, self)->_isHidden ? 0x80000000 : 0;
        // TODO: there are almost certainly more vFlags

        [coder encodeInt: vFlags forKey: @"NSvFlags"];
        if (NS_EXTRA(NSView, self)->_clipsToBounds)
            [coder encodeBool: YES forKey: @"NSViewClipsToBoundsKeyName"];
        [coder encodeRect: _frame forKey: @"NSFrame"];
        [coder encodeRect: _bounds forKey: @"NSBounds"];
        [coder encodeInt: NS_EXTRA(NSView, self)->_tag forKey: @"NSTag"];
        // TODO: do we need to order the subviews here in back-to-front order ourselves?
        [coder encodeObject: _subviews forKey: @"NSSubviews"];
        [coder encodeObject: _window forKey: @"NSWindow"];
        [coder encodeObject: _superview forKey: @"NSSuperview"];
        [coder encodeObject: NS_EXTRA(NSView, self)->_nextKeyView forKey: @"NSNextKeyView"];
        [coder encodeObject: NS_EXTRA(NSView, self)->_shadow forKey: @"NSViewShadow"];
        [coder encodeObject: NS_EXTRA(NSView, self)->_compositingFilter
                     forKey: @"NSViewCompositeFilter"];
        //[coder encodeObject: _backgroundFilters
        //             forKey: @"NSViewBackgroundFilters"];
        [coder encodeObject: NS_EXTRA(NSView, self)->_animations forKey: @"NSViewAnimations"];
        [coder encodeBool: NS_EXTRA(NSView, self)->_canDrawConcurrently
                   forKey: @"NSViewCanDrawConcurrently"];
        [coder encodeBool: NS_EXTRA(NSView, self)->_wantsLayer forKey: @"NSViewIsLayerTreeHost"];
        [coder encodeInteger: NS_EXTRA(NSView, self)->_layerContentsRedrawPolicy
                      forKey: @"NSViewLayerContentsRedrawPolicy"];
        [coder encodeObject: NS_EXTRA(NSView, self)->_contentFilters forKey: @"NSViewContentFilters"];
        [coder encodeBool: NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurface
                   forKey: @"NSViewWantsBestResolutionOpenGLSurface"];

        // Auto Layout state, under the keys nibs use: a flag for views laid out by constraints,
        // the constraints that were set up in Interface Builder (the others are rebuilt by code),
        // and the content hugging and compression resistance priorities when they are not the
        // defaults, as {horizontal, vertical} sizes.
        if (![self translatesAutoresizingMaskIntoConstraints])
            [coder encodeBool: YES forKey: @"NSDoNotTranslateAutoresizingMask"];
        NSMutableArray *archivedConstraints = nil;
        for (NSLayoutConstraint *constraint in [self constraints]) {
            if ([constraint shouldBeArchived]) {
                if (archivedConstraints == nil)
                    archivedConstraints = [NSMutableArray array];
                [archivedConstraints addObject: constraint];
            }
        }
        if (archivedConstraints != nil)
            [coder encodeObject: archivedConstraints forKey: @"NSViewConstraints"];
        NSSize hugging = NSMakeSize([self contentHuggingPriorityForOrientation: NSLayoutConstraintOrientationHorizontal],
                                    [self contentHuggingPriorityForOrientation: NSLayoutConstraintOrientationVertical]);
        if (hugging.width != [self _defaultContentHuggingPriorityForOrientation: NSLayoutConstraintOrientationHorizontal] ||
            hugging.height != [self _defaultContentHuggingPriorityForOrientation: NSLayoutConstraintOrientationVertical])
            [coder encodeObject: NSStringFromSize(hugging) forKey: @"NSHuggingPriority"];
        NSSize compression = NSMakeSize([self contentCompressionResistancePriorityForOrientation: NSLayoutConstraintOrientationHorizontal],
                                        [self contentCompressionResistancePriorityForOrientation: NSLayoutConstraintOrientationVertical]);
        if (compression.width != NSLayoutPriorityDefaultHigh || compression.height != NSLayoutPriorityDefaultHigh)
            [coder encodeObject: NSStringFromSize(compression) forKey: @"NSAntiCompressionPriority"];
    } else {
        [NSException raise: NSInvalidArchiveOperationException
                    format: @"TODO: support unkeyed encoding in NSView"];
    }
}

// The Auto Layout state of a view archive: the translation of the autoresizing mask, the content
// priorities and the constraints. It is shared with NSCustomView, which makes a view of a custom
// class from the archive of a stand-in.
- (void) _decodeAutoLayoutStateFromKeyedCoder: (NSKeyedUnarchiver *) coder {
    // Auto Layout state. The nib key is the inverse of the property, and is only there for views
    // that are laid out by constraints.
    if ([coder containsValueForKey: @"NSDoNotTranslateAutoresizingMask"])
        NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints =
                ![coder decodeBoolForKey: @"NSDoNotTranslateAutoresizingMask"];
    if ([coder containsValueForKey: @"NSHuggingPriority"]) {
        NSSize priorities = NSSizeFromString([coder decodeObjectForKey: @"NSHuggingPriority"]);

        [self setContentHuggingPriority: priorities.width forOrientation: NSLayoutConstraintOrientationHorizontal];
        [self setContentHuggingPriority: priorities.height forOrientation: NSLayoutConstraintOrientationVertical];
    }
    if ([coder containsValueForKey: @"NSAntiCompressionPriority"]) {
        NSSize priorities = NSSizeFromString([coder decodeObjectForKey: @"NSAntiCompressionPriority"]);

        [self setContentCompressionResistancePriority: priorities.width
                                       forOrientation: NSLayoutConstraintOrientationHorizontal];
        [self setContentCompressionResistancePriority: priorities.height
                                       forOrientation: NSLayoutConstraintOrientationVertical];
    }
    // The items of the constraints are this view and its subviews, which are decoded by now.
    [self addConstraints: [coder decodeObjectForKey: @"NSViewConstraints"]];
}

- initWithCoder: (NSCoder *) coder {
    // Decoding the next responder (the superview) can decode the whole
    // hierarchy around this view, and the superview then creates the layer of
    // this still unfinished view from its alpha value. A nib that refers to a
    // control before its superview (as the connectors of user defined runtime
    // attributes do) reaches that state, so the alpha value must be set before
    // the superclass decodes anything.
    NS_EXTRA(NSView, self)->_alphaValue = 1.0;
    [super initWithCoder: coder];

    // The defaults; the Auto Layout state of the archive is decoded below.
    NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints = YES;
    // A new view starts with a pending constraint update. Evidence: macOS (Pomlet
    // tests/appkit/IntrinsicSizeCache.m, 3640fa931).
    NS_EXTRA(NSView, self)->_needsUpdateConstraints = YES;
    NS_EXTRA(NSView, self)->_allowedTouchTypes = NSTouchTypeMaskDirect;
    [self _setDefaultLayoutPriorities];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        unsigned vFlags = [keyed decodeIntForKey: @"NSvFlags"];

        _frame = NSZeroRect;
        if ([keyed containsValueForKey: @"NSFrame"])
            _frame = [keyed decodeRectForKey: @"NSFrame"];
        else if ([keyed containsValueForKey: @"NSFrameSize"])
            _frame.size = [keyed decodeSizeForKey: @"NSFrameSize"];

        if ([keyed containsValueForKey: @"NSBounds"]) {
            _bounds = [keyed decodeRectForKey: @"NSBounds"];
        } else {
            _bounds.origin = NSMakePoint(0, 0);
            _bounds.size = _frame.size;
        }
        _window = nil;
        _superview = nil;
        _subviews = [NSMutableArray new];
        NS_EXTRA(NSView, self)->_postsNotificationOnFrameChange = YES;
        NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange = YES;
        NS_EXTRA(NSView, self)->_autoresizingMask = vFlags & 0x3F;
        if ([keyed containsValueForKey: @"NSvFlags"])
            NS_EXTRA(NSView, self)->_autoresizesSubviews = (vFlags & 0x100) ? YES : NO;
        // Despite the fact it appears _autoresizesSubviews is encoded in the
        // flags, it should always be ON
        // *** Do not turn off or base on the flags unless you have an
        // alternative for enabling it when it should be.
        NS_EXTRA(NSView, self)->_autoresizesSubviews = YES;
        NS_EXTRA(NSView, self)->_isHidden = (vFlags & 0x80000000) ? YES : NO;
        // An archive without the key leaves the SDK-dependent default.
        if ([keyed containsValueForKey: @"NSViewWantsBestResolutionOpenGLSurface"]) {
            NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurface = [keyed
                    decodeBoolForKey: @"NSViewWantsBestResolutionOpenGLSurface"];
            NS_EXTRA(NSView, self)->_wantsBestResolutionOpenGLSurfaceSet = YES;
        }
        NS_EXTRA(NSView, self)->_tag = 0; // IB assigns a default tag id of 0 - which is different from
                  // the default in the docs.
        if ([keyed containsValueForKey: @"NSTag"])
            NS_EXTRA(NSView, self)->_tag = [keyed decodeIntForKey: @"NSTag"];

        // Subviews come in from the nib in back to front order
        [_subviews
                addObjectsFromArray: [keyed decodeObjectForKey: @"NSSubviews"]];
        [_subviews
                makeObjectsPerformSelector: @selector(viewWillMoveToSuperview:)
                                withObject: self];
        [_subviews makeObjectsPerformSelector: @selector(_setSuperview:)
                                   withObject: self];
        [_subviews
                makeObjectsPerformSelector: @selector(viewDidMoveToSuperview)];

        _window = [keyed decodeObjectForKey: @"NSWindow"];
        _superview = [keyed decodeObjectForKey: @"NSSuperview"];
        [self setNextKeyView: [keyed decodeObjectForKey: @"NSNextKeyView"]];

        if ([keyed containsValueForKey: @"NSViewShadow"])
            [self setShadow: [keyed decodeObjectForKey: @"NSViewShadow"]];

        if ([keyed containsValueForKey: @"NSViewCompositeFilter"])
            [self setCompositingFilter:
                            [keyed decodeObjectForKey:
                                            @"NSViewCompositeFilter"]];

        if ([keyed containsValueForKey: @"NSViewBackgroundFilters"])
            [self setBackgroundFilters:
                            [keyed decodeObjectForKey:
                                            @"NSViewBackgroundFilters"]];

        if ([keyed containsValueForKey: @"NSViewAnimations"])
            [self setAnimations:
                            [keyed decodeObjectForKey: @"NSViewAnimations"]];

        if ([keyed containsValueForKey: @"NSUserInterfaceItemIdentifier"]) {
            NS_EXTRA(NSView, self)->_identifier = [[keyed decodeObjectForKey: @"NSUserInterfaceItemIdentifier"] copy];
        } else if ([keyed containsValueForKey: @"NSReuseIdentifierKey"]) {
            NS_EXTRA(NSView, self)->_identifier = [[keyed decodeObjectForKey: @"NSReuseIdentifierKey"] copy];
        } else if ([keyed containsValueForKey: @"NSIdentifier"]) {
            NS_EXTRA(NSView, self)->_identifier = [[keyed decodeObjectForKey: @"NSIdentifier"] copy];
        }

        [self setCanDrawConcurrently:
                        [keyed decodeBoolForKey: @"NSViewCanDrawConcurrently"]];

        if ([keyed containsValueForKey: @"NSViewClipsToBoundsKeyName"])
            NS_EXTRA(NSView, self)->_clipsToBounds = [keyed decodeBoolForKey: @"NSViewClipsToBoundsKeyName"];

        [self _decodeAutoLayoutStateFromKeyedCoder: keyed];

        // TODO: NSViewLayoutGuides, ...

        NS_EXTRA(NSView, self)->_needsDisplay = YES;
        NS_EXTRA(NSView, self)->_invalidRectCount = 0;
        NS_EXTRA(NSView, self)->_invalidRects = NULL;
        NS_EXTRA(NSView, self)->_trackingAreas = [[NSMutableArray alloc] init];
        [self setWantsLayer:
                        [keyed decodeBoolForKey: @"NSViewIsLayerTreeHost"]];

        NS_EXTRA(NSView, self)->_layerContentsRedrawPolicy =
                [keyed decodeIntegerForKey: @"NSViewLayerContentsRedrawPolicy"];

        NS_EXTRA(NSView, self)->_contentFilters =
                [[keyed decodeObjectForKey: @"NSViewContentFilters"] retain];
    } else {
        NSInteger version = [coder versionForClassName: @"NSView"];

        union {
            _VFlags vf;
            uint32_t value;
        } vflags;

        vflags.value = 0;

        if (version <= 16) {
            float dummy;
            [coder decodeValuesOfObjCTypes: "f", &dummy];

            _frame = [coder decodeRect];
            _bounds = [coder decodeRect];
            _superview = [coder decodeObject];
            _window = [coder decodeObject];

            unsigned short flags1, flags2;
            id obj;

            [coder decodeValuesOfObjCTypes: "@ss@", &_subviews, &flags1,
                                            &flags2, &obj];
            [obj release];

            vflags.vf.rotatedFromBase = (flags1 & 0x400) != 0;
            vflags.vf.rotatedOrScaledFromBase = vflags.vf.validGState =
                    (flags1 & 0x200) != 0;
            vflags.vf.autosizing = (flags2 & 0xFC00) >> 10;
            vflags.vf.autoresizeSubviews = (flags2 & 0x200) != 0;
            vflags.vf.wantsGState = (flags2 & 0x10) != 0;

            if (version < 1) {
                // macOS reads the version 1 layout before refusing it.
                [NSException raise: @"NSObjectInaccessibleException"
                            format: @"-[NSView initWithCoder:]: found NSView object version %ld; cannot unarchive NSView versions less than 1.",
                                    (long) version];
            }
        } else if (version <= 40) {
            _frame = [coder decodeRect];
            _bounds = [coder decodeRect];

            _superview = [coder decodeObject];
            _window = [coder decodeObject];

            id dummy, frameMatrix;
            [coder decodeValuesOfObjCTypes: "@@@@", &_subviews, &dummy,
                                            &frameMatrix, &NS_EXTRA(NSView, self)->_draggedTypes];
            [dummy release];
            [frameMatrix release];

            // Four flag bytes (five from version 25): rotated, rotated or
            // scaled, the autoresizing mask, whether subviews autoresize.
            // The fifth byte is read and kept out of the way: no property
            // that is observable on macOS changes with it.
            uint8_t flags1 = 0, flags2 = 0, flags3 = 0, flags4 = 0, flags5 = 0;
            [coder decodeValuesOfObjCTypes: "c", &flags1];
            [coder decodeValuesOfObjCTypes: "c", &flags2];
            [coder decodeValuesOfObjCTypes: "c", &flags3];
            [coder decodeValuesOfObjCTypes: "c", &flags4];

            vflags.vf.rotatedFromBase = flags1 & 1;
            vflags.vf.rotatedOrScaledFromBase = flags2 & 1;
            vflags.vf.autosizing = flags3 & 0x3F;
            vflags.vf.autoresizeSubviews = flags4 & 1;

            if (version >= 25) {
                [coder decodeValuesOfObjCTypes: "c", &flags5];
                [self setNextKeyView: [coder decodeObject]];
                // A second object follows the next key view; macOS keeps it
                // in a place that is not visible through the public API.
                [coder decodeObject];
            }
        } else {
            int flags;
            [coder decodeValuesOfObjCTypes: "i", &flags];

            vflags.value = flags & 0xFFC00000;

            id drawMatrix, frameMatrix;

            float fx, fy, fw, fh;
            float bx, by, bw, bh;
            [coder decodeValuesOfObjCTypes: "@@@@ffffffff", &_subviews,
                                            &drawMatrix, &frameMatrix, &NS_EXTRA(NSView, self)->_draggedTypes,
                                            &fx, &fy, &fw, &fh, &bx, &by, &bw,
                                            &bh];

            // Discard for now
            [drawMatrix release];
            [frameMatrix release];

            _frame = NSMakeRect(fx, fy, fw, fh);
            _bounds = NSMakeRect(bx, by, bw, bh);

            _superview = [coder decodeObject];
            _window = [coder decodeObject];
            [self setNextKeyView: [coder decodeObject]];
            [coder decodeObject];
        }

        // Archives hold the subviews in an immutable or mutable array; the
        // view mutates its own.
        {
            NSMutableArray *subviews = [[NSMutableArray alloc] initWithArray: _subviews];

            [_subviews release];
            _subviews = subviews;
        }

        NS_EXTRA(NSView, self)->_autoresizingMask = vflags.vf.autosizing;
        NS_EXTRA(NSView, self)->_autoresizesSubviews = vflags.vf.autoresizeSubviews;
    }

    return self;
}

- init {
    return [self initWithFrame: NSZeroRect];
}

- initWithFrame: (NSRect) frame {
    _frame = frame;
    _bounds.origin = NSMakePoint(0, 0);
    _bounds.size = frame.size;
    _window = nil;
    NS_EXTRA(NSView, self)->_menu = nil;
    _superview = nil;
    _subviews = [NSMutableArray new];
    NS_EXTRA(NSView, self)->_postsNotificationOnFrameChange = YES;
    NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange = YES;
    NS_EXTRA(NSView, self)->_autoresizesSubviews = YES;
    NS_EXTRA(NSView, self)->_autoresizingMask = NSViewNotSizable;
    NS_EXTRA(NSView, self)->_tag = -1; // according to the docs - loading from a nib gets a default of
               // 0.
    NS_EXTRA(NSView, self)->_needsDisplay = YES;
    NS_EXTRA(NSView, self)->_invalidRectCount = 0;
    NS_EXTRA(NSView, self)->_invalidRects = NULL;
    NS_EXTRA(NSView, self)->_trackingAreas = [[NSMutableArray alloc] init];

    NS_EXTRA(NSView, self)->_validTransforms = NO;
    NS_EXTRA(NSView, self)->_transformFromWindow = CGAffineTransformIdentity;
    NS_EXTRA(NSView, self)->_transformToWindow = CGAffineTransformIdentity;
    NS_EXTRA(NSView, self)->_transformToLayer = CGAffineTransformIdentity;

    // according to some Apple sample code ("Creating a Custom Metal View"),
    // it's valid for a subclass of NSView to set `wantsLayer` before invoking the superclass `initWithFrame:`.
    // thus, we might have a layer context already but with an incorrect frame.
    [NS_EXTRA(NSView, self)->_layerContext setFrame: _frame];

    NS_EXTRA(NSView, self)->_translatesAutoresizingMaskIntoConstraints = YES;
    // A new view starts with a pending constraint update. Evidence: macOS (Pomlet
    // tests/appkit/IntrinsicSizeCache.m, 3640fa931).
    NS_EXTRA(NSView, self)->_needsUpdateConstraints = YES;
    NS_EXTRA(NSView, self)->_alphaValue = 1.0;
    NS_EXTRA(NSView, self)->_allowedTouchTypes = NSTouchTypeMaskDirect;
    [self _setDefaultLayoutPriorities];

    return self;
}

static void cancelToolTipsOfView(NSView *view);

- (void) dealloc {
    [NSLayoutConstraint deactivateConstraints:[self constraints]];
    removeFromKeyViewLoop(self);

    // Do this first?
    [self _unbindAllBindings];

    _window = nil;
    [NS_EXTRA(NSView, self)->_menu release];

    _superview = nil;
    [_subviews makeObjectsPerformSelector: @selector(_setSuperview:)
                               withObject: nil];

    [_subviews release];
    [NS_EXTRA(NSView, self)->_draggedTypes release];
    cancelToolTipsOfView(self);
    [NS_EXTRA(NSView, self)->_trackingAreas release];
    [NS_EXTRA(NSView, self)->_contentFilters release];
    [NS_EXTRA(NSView, self)->_constraints makeObjectsPerformSelector: @selector(_detachFromOwner:) withObject: self];
    [NS_EXTRA(NSView, self)->_constraints release];

    if (NS_EXTRA(NSView, self)->_invalidRects != NULL)
        NSZoneFree(NULL, NS_EXTRA(NSView, self)->_invalidRects);

    if (NS_EXTRA(NSView, self)->_rectsBeingRedrawn != NULL) {
        NSZoneFree(NULL, NS_EXTRA(NSView, self)->_rectsBeingRedrawn);
    }
    [_layer release];

    retireLayerContext(self);

    [NS_EXTRA(NSView, self)->_identifier release];
    for (NSGestureRecognizer *recognizer in NS_EXTRA(NSView, self)->_gestureRecognizers)
        [recognizer _setView: nil];
    [NS_EXTRA(NSView, self)->_gestureRecognizers release];
    [NS_EXTRA(NSView, self)->_safeAreaLayoutGuide _setSafeAreaOwner: nil];
    [NS_EXTRA(NSView, self)->_safeAreaLayoutGuide release];

    NS_EXTRA_FREE(NSView, self);
    [super dealloc];
}

static void invalidateTransform(NSView *self) {
    NS_EXTRA(NSView, self)->_validTransforms = NO;
    NS_EXTRA(NSView, self)->_validTrackingAreas = NO;

    for (NSView *check in self->_subviews)
        invalidateTransform(check);
}

static CGAffineTransform concatViewTransform(CGAffineTransform result,
                                             NSView *view, NSView *superview,
                                             BOOL doFrame, BOOL flip)
{
    NSRect bounds = [view bounds];
    NSRect frame = [view frame];

    if (doFrame)
        result = CGAffineTransformTranslate(result, frame.origin.x,
                                            frame.origin.y);

    // Apply bounds scaling to fit in the frame
    // Empty bounds have no defined scale on that axis. Preserve translation
    // and the other axis rather than introducing 0/0 into the view hierarchy.
    CGFloat scaleX = NSWidth(bounds) == 0 ? 1 : NSWidth(frame) / NSWidth(bounds);
    CGFloat scaleY = NSHeight(bounds) == 0 ? 1 : NSHeight(frame) / NSHeight(bounds);
    CGAffineTransform scale =
            CGAffineTransformMakeScale(scaleX, scaleY);
    result = CGAffineTransformConcat(scale, result);

    if (flip) {
        CGAffineTransform flip =
                CGAffineTransformMake(1, 0, 0, -1, 0, bounds.size.height);

        result = CGAffineTransformConcat(flip, result);
    }
    result = CGAffineTransformTranslate(result, -bounds.origin.x,
                                        -bounds.origin.y);

    return result;
}

- (CGAffineTransform) createTransformToWindow {
    CGAffineTransform result;
    NSView *superview = [self superview];
    BOOL doFrame = YES;
    BOOL flip;

    if (superview == nil) {
        result = CGAffineTransformIdentity;
        flip = [self isFlipped];
    } else {
        result = [superview transformToWindow];
        flip = ([self isFlipped] != [superview isFlipped]);
    }

    result = concatViewTransform(result, self, superview, doFrame, flip);

    return result;
}

// The scale from the view's bounds to its frame, which a backing layer applies on screen.
static CGSize boundsScale(NSView *self) {
    NSSize bounds = self->_bounds.size;
    NSSize frame = self->_frame.size;

    return CGSizeMake(bounds.width != 0 ? frame.width / bounds.width : 1,
                      bounds.height != 0 ? frame.height / bounds.height : 1);
}

// Maps the bounds into the frame-sized bitmap a layer-backed view draws into, so bounds
// smaller or larger than the frame are scaled as when the view draws into its window.
// Test: tests/appkit/BackingComposition.m (checkGeometry, scaled).
- (CGAffineTransform) createTransformToLayer {
    CGAffineTransform result = CGAffineTransformIdentity;
    NSRect bounds = [self bounds];
    CGSize scale = boundsScale(self);

    if ([self isFlipped]) {
        CGAffineTransform flip =
                CGAffineTransformMake(1, 0, 0, -1, 0, _frame.size.height);

        result = CGAffineTransformConcat(flip, result);
    }
    result = CGAffineTransformScale(result, scale.width, scale.height);
    result = CGAffineTransformTranslate(result, -bounds.origin.x,
                                        -bounds.origin.y);

    return result;
}

// Only views that clip to their bounds clip their subviews; a subview paints wherever it
// lies inside its clipping ancestors (clipsToBounds NO, the default since the macOS 14 SDK). The visible rect
// is the part of the bounds in that area. Evidence: tests/appkit/ClippingArchiveRoundTrip.m,
// ClipViewViewport.m.
static NSRect calculatePaintRect(NSView *self) {
    if ([self isHiddenOrHasHiddenAncestor])
        return NSZeroRect;

    NSView *superview = [self superview];

    if (superview == nil)
        return [self bounds];

    NSRect result = [self convertRect: [superview _paintRect] fromView: superview];

    if ([self clipsToBounds])
        result = NSIntersectionRect(result, [self bounds]);
    return result;
}

- (NSRect) calculateVisibleRect {
    return NSIntersectionRect(NS_EXTRA(NSView, self)->_paintRect, [self bounds]);
}

// Places the layer at the view's frame and flips its geometry where the view's
// flipping differs from that of the layer it is in: the superview's layer, or none for a root
// layer. The layer's coordinates are then the view's own, so layers an application adds to a
// flipped view's layer are placed top-down, as on macOS. Evidence: tests/appkit/ViewLayerFlip.m
// (native oracle on macOS 26: geometryFlipped is the view's flip XOR its attached parent's,
// contentsAreFlipped is the view's flip, and layer and view conversions agree).
// Test: tests/appkit-layer-flipped-superview.m
static void configureLayerPosition(NSView *self) {
    CALayer *layer = self->_layer;
    NSView *superview = self->_superview;

    if (layer == nil)
        return;

    BOOL attached = [layer superlayer] != nil && [layer superlayer] == [superview layer];

    [layer setAnchorPoint: CGPointMake(0, 0)];
    [layer setPosition: [layer superlayer] == nil ? CGPointZero : self->_frame.origin];
    [layer setGeometryFlipped: [self isFlipped] != (attached && [superview isFlipped])];
}

// A backing layer has the window's pixels per point, so its bitmap lands on the window's pixels as it is
// instead of being resampled to them.
static CGFloat layerBackingScale(NSView *self) {
    CGFloat scale = self->_window != nil ? [self->_window backingScaleFactor] : 1;

    return scale > 0 ? scale : 1;
}

// The bitmap -lockFocus draws a backing layer into: the frame in the layer's pixels.
static CGSize layerPixelSize(NSView *self) {
    CGFloat scale = [self->_layer contentsScale];
    CGFloat width = ceil(self->_frame.size.width * scale - 0.001);
    CGFloat height = ceil(self->_frame.size.height * scale - 0.001);

    return CGSizeMake(width > 0 ? width : 0, height > 0 ? height : 0);
}

static inline void configureLayerGeometry(NSView *self) {
    CALayer *layer = self->_layer;

    if (layer == nil)
        return;

    [CATransaction begin];
    [CATransaction setDisableActions: YES];

    configureLayerPosition(self);
    [layer setBounds: self->_bounds];
    // The layer keeps the view's coordinates; its transform scales them to the frame, so
    // it covers the frame in its superlayer. A hosted layer's transform is the application's, as is one that
    // does more than scale.
    CGAffineTransform transform = [layer affineTransform];
    CGSize scale = boundsScale(self);
    if (!NS_EXTRA(NSView, self)->_layerIsHosted && transform.b == 0 && transform.c == 0 &&
        transform.tx == 0 && transform.ty == 0 && (transform.a != scale.width || transform.d != scale.height))
        [layer setAffineTransform: CGAffineTransformMakeScale(scale.width, scale.height)];
    if (!NS_EXTRA(NSView, self)->_layerIsHosted && [layer contentsScale] != layerBackingScale(self))
        [layer setContentsScale: layerBackingScale(self)];
    [CATransaction commit];
}

static inline void buildTransformsIfNeeded(NSView *self) {
    if (!NS_EXTRA(NSView, self)->_validTransforms) {
        NS_EXTRA(NSView, self)->_transformToWindow = [self createTransformToWindow];
        NS_EXTRA(NSView, self)->_transformFromWindow =
                CGAffineTransformInvert(NS_EXTRA(NSView, self)->_transformToWindow);
        NS_EXTRA(NSView, self)->_transformToLayer = [self createTransformToLayer];
        NS_EXTRA(NSView, self)->_validTransforms = YES;

        NS_EXTRA(NSView, self)->_paintRect = calculatePaintRect(self);
        NS_EXTRA(NSView, self)->_visibleRect = [self calculateVisibleRect];
        configureLayerGeometry(self);
    }
}

- (CGAffineTransform) transformFromWindow {
    buildTransformsIfNeeded(self);

    return NS_EXTRA(NSView, self)->_transformFromWindow;
}

- (CGAffineTransform) transformToWindow {
    buildTransformsIfNeeded(self);

    return NS_EXTRA(NSView, self)->_transformToWindow;
}

- (CGAffineTransform) transformToLayer {
    buildTransformsIfNeeded(self);

    return NS_EXTRA(NSView, self)->_transformToLayer;
}

- (NSRect) frame {
    return _frame;
}

- (CGFloat) frameRotation {
    return NS_EXTRA(NSView, self)->_frameRotation;
}

- (CGFloat) frameCenterRotation {
    NSUnimplementedMethod();
    return 0.;
}

- (NSRect) bounds {
    return _bounds;
}

- (CGFloat) boundsRotation {
    return NS_EXTRA(NSView, self)->_boundsRotation;
}

- (BOOL) isRotatedFromBase {
    NSUnimplementedMethod();
    return NO;
}

- (BOOL) isRotatedOrScaledFromBase {
    NSUnimplementedMethod();
    return NO;
}

- (void) translateOriginToPoint: (NSPoint) point {
    NSUnimplementedMethod();
}

- (void) rotateByAngle: (CGFloat) angle {
    [self setBoundsRotation: [self boundsRotation] + angle];
}

- (BOOL) postsFrameChangedNotifications {
    return NS_EXTRA(NSView, self)->_postsNotificationOnFrameChange;
}

- (BOOL) postsBoundsChangedNotifications {
    return NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange;
}

- (void) scaleUnitSquareToSize: (NSSize) size {
    // Negative and infinite factors are accepted, as on macOS. A zero or NaN
    // factor cannot produce usable bounds; macOS aborts the process there, so
    // raising an exception is the conservative replacement for a crash.
    if (isnan(size.width) || isnan(size.height) ||
            size.width == 0 || size.height == 0)
        [NSException raise: NSInvalidArgumentException
                    format: @"scaleUnitSquareToSize: requires non-zero, non-NaN dimensions"];

    if (size.width == 1.0 && size.height == 1.0)
        return;

    NSRect bounds = [self bounds];
    bounds.origin.x /= size.width;
    bounds.origin.y /= size.height;
    bounds.size.width /= size.width;
    bounds.size.height /= size.height;
    if (!isfinite(bounds.origin.x) || !isfinite(bounds.origin.y) ||
            !isfinite(bounds.size.width) || !isfinite(bounds.size.height))
        [NSException raise: NSInvalidArgumentException
                    format: @"scaleUnitSquareToSize: produces non-finite bounds"];
    // A negative factor mirrors the axis; the bounds keep a positive size and
    // the origin moves to the other edge.
    if (bounds.size.width < 0) {
        bounds.origin.x += bounds.size.width;
        bounds.size.width = -bounds.size.width;
    }
    if (bounds.size.height < 0) {
        bounds.origin.y += bounds.size.height;
        bounds.size.height = -bounds.size.height;
    }
    [self setBounds: bounds];
}

- (NSWindow *) window {
    return _window;
}

- (NSView *) superview {
    return _superview;
}

- (BOOL) isDescendantOf: (NSView *) other {
    NSView *check = self;

    do {
        if (check == other)
            return YES;

        check = [check superview];
    } while (check != nil);

    return NO;
}

- (NSView *) ancestorSharedWithView: (NSView *) view {
    // The closest view that is the receiver, or an ancestor of it, and that
    // is also the other view or one of its ancestors.
    for (NSView *candidate = self; candidate != nil;
            candidate = [candidate superview]) {
        if ([view isDescendantOf: candidate])
            return candidate;
    }
    return nil;
}

- (NSScrollView *) enclosingScrollView {
    id result = [self superview];

    for (; result != nil; result = [result superview])
        if ([result isKindOfClass: [NSScrollView class]])
            return result;

    return nil;
}

- (NSRect) adjustScroll: (NSRect) toRect {
    return toRect;
}

- (NSArray *) subviews {
    // The storage can be taken away with -_setSubviewsIvar:.
    return _subviews ? _subviews : [NSArray array];
}

// SPI. The array that holds the subviews, not a copy. The setter only assigns:
// the caller owns the array it passes in and the one it replaces, and sets
// the original back, which lets a view hide its subviews for a while (WebKit
// does this while it draws or archives a view).
- (NSMutableArray *) _subviewsIvar {
    return _subviews;
}

- (void) _setSubviewsIvar: (NSMutableArray *) subviews {
    _subviews = subviews;
}

// SPI. A view that draws its descendants itself; they report that they are
// drawn by an ancestor. Darling's display still draws such descendants.
- (void) _setDrawsOwnDescendants: (BOOL) flag {
    NS_EXTRA(NSView, self)->_drawsOwnDescendants = flag;
}

- (BOOL) _drawsOwnDescendants {
    return NS_EXTRA(NSView, self)->_drawsOwnDescendants;
}

// SPI. What kind of interface the view is part of (WebKit's
// NSViewSemanticContext; 8 is a form). It is the view's own value, 0 unless
// set: subviews don't inherit it and it isn't archived.
- (NSInteger) _semanticContext {
    return NS_EXTRA(NSView, self)->_semanticContext;
}

- (void) _setSemanticContext: (NSInteger) context {
    NS_EXTRA(NSView, self)->_semanticContext = context;
}

- (BOOL) _drawnByAncestor {
    for (NSView *view = _superview; view != nil; view = view->_superview)
        if (NS_EXTRA(NSView, view)->_drawsOwnDescendants)
            return YES;
    return NO;
}

// SPI. The last view of the part of the key view loop that starts at this view
// and stays inside it: the next key views are followed while they are
// descendants of this view, and the view itself is the answer when its next
// key view is outside it.
- (NSView *) _findLastViewInKeyViewLoop {
    NSView *last = self;
    NSMutableSet *visited = [NSMutableSet set];
    for (NSView *next = [self nextKeyView];
         next != nil && next != self && [next isDescendantOf: self] && ![visited containsObject: next];
         next = [next nextKeyView]) {
        [visited addObject: next];
        last = next;
    }
    return last;
}

- (BOOL) autoresizesSubviews {
    return NS_EXTRA(NSView, self)->_autoresizesSubviews;
}

- (NSAutoresizingMaskOptions) autoresizingMask {
    return NS_EXTRA(NSView, self)->_autoresizingMask;
}

- (NSFocusRingType) focusRingType {
    return NS_EXTRA(NSView, self)->_focusRingType;
}

- (NSInteger) tag {
    return NS_EXTRA(NSView, self)->_tag;
}

- (BOOL) isFlipped {
    return NO;
}

- (BOOL) isOpaque {
    return NO;
}

- (BOOL) isDrawingFindIndicator {
    // A find indicator is active only while AppKit paints its transient
    // search highlight. Cocotron has no such painting pass yet.
    return NO;
}

- (CGFloat) alphaValue {
    return NS_EXTRA(NSView, self)->_alphaValue;
}

// Applied through the backing layer; views drawn without one ignore it.
- (void) setAlphaValue: (CGFloat) alpha {
    NS_EXTRA(NSView, self)->_alphaValue = alpha;
    [_layer setOpacity: alpha];
}

- (int) gState {
    return 0;
}

- (NSRect) visibleRect {
    buildTransformsIfNeeded(self);

    return NS_EXTRA(NSView, self)->_visibleRect;
}

- (NSRect) _paintRect {
    buildTransformsIfNeeded(self);

    return NS_EXTRA(NSView, self)->_paintRect;
}

- (BOOL) wantsDefaultClipping {
    // Documented default: the view is clipped to its bounds before drawing.
    return YES;
}

- (NSBitmapImageRep *) bitmapImageRepForCachingDisplayInRect: (NSRect) rect {
    CGFloat scale = [_window backingScaleFactor];

    if (scale < 1)
        scale = 1;
    rect = NSIntersectionRect(rect, [self bounds]);
    NSInteger width = (NSInteger) ceil(NSWidth(rect) * scale);
    NSInteger height = (NSInteger) ceil(NSHeight(rect) * scale);

    if (width <= 0 || height <= 0)
        return nil;
    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                         pixelsWide: width
                                                                         pixelsHigh: height
                                                                      bitsPerSample: 8
                                                                    samplesPerPixel: 4
                                                                           hasAlpha: YES
                                                                           isPlanar: NO
                                                                     colorSpaceName: NSDeviceRGBColorSpace
                                                                        bytesPerRow: 0
                                                                       bitsPerPixel: 0] autorelease];

    // The size is in points, so a backing-scale snapshot draws at the size of the rect.
    // Pomlet ddbb594ea.
    [bitmap setSize: rect.size];
    return bitmap;
}

// The view that a first responder stands for in focus ring drawing: the view itself, or the control that a field
// editor is editing.
static NSView *focusRingViewForResponder(NSResponder *responder) {
    if ([responder isKindOfClass: [NSView class]]) {
        if ([responder isKindOfClass: [NSText class]] && [(NSText *) responder isFieldEditor]) {
            id delegate = [(NSText *) responder delegate];

            if ([delegate isKindOfClass: [NSView class]])
                return delegate;
        }
        return (NSView *) responder;
    }
    return nil;
}

// A view shows a focus ring while it has the keyboard focus (or its field editor does) in the key window, unless
// its focus ring type is NSFocusRingTypeNone, and only if it reports a mask for the ring.
static BOOL viewShowsFocusRing(NSView *view) {
    NSWindow *window = [view window];

    if (window == nil || [view isHidden] || ![window isKeyWindow])
        return NO;
    if (focusRingViewForResponder([window firstResponder]) != view)
        return NO;

    NSFocusRingType type = [view focusRingType];

    if (type == NSFocusRingTypeDefault)
        type = [[view class] defaultFocusRingType];
    if (type == NSFocusRingTypeNone)
        return NO;
    return [view _focusRingShape] != nil || !NSIsEmptyRect([view focusRingMaskBounds]);
}

static BOOL anySubviewShowsFocusRing(NSView *view) {
    for (NSView *child in [view subviews]) {
        if (viewShowsFocusRing(child))
            return YES;
    }
    return NO;
}

// Draws the focus rings of the subviews that have one, outside the shape of their mask. A ring reaches outside the
// view that owns it, so it is drawn by the superview, over the subviews, in its coordinates and clip; the port's
// clip is the rectangle being drawn, so a ring is painted again only together with the pixels under it.
static void drawSubviewFocusRings(NSView *view, CGContextRef port) {
    for (NSView *child in [view subviews]) {
        if (!viewShowsFocusRing(child))
            continue;

        NSRect frame = [child frame];
        NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithGraphicsPort: port flipped: [child isFlipped]];

        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: context];
        CGContextSaveGState(port);
        CGContextTranslateCTM(port, frame.origin.x, frame.origin.y);
        if ([child isFlipped] != [view isFlipped]) {
            CGContextTranslateCTM(port, 0, frame.size.height);
            CGContextScaleCTM(port, 1, -1);
        }
        CGContextTranslateCTM(port, -[child bounds].origin.x, -[child bounds].origin.y);
        [context _setFocusRingPlacement: (NSInteger) NSFocusRingOnly + 1 outerOnly: YES];
        NSBezierPath *shape = [child _focusRingShape];

        if (shape != nil)
            [shape fill];
        else
            [child drawFocusRingMask];
        CGContextRestoreGState(port);
        [NSGraphicsContext restoreGraphicsState];
    }
}

// A view draws with its effective appearance as the current drawing appearance,
// so that dynamic colors and named images resolve for the view's appearance, not the application's.
static void drawInAppearance(NSView *view, void (^draw)(void)) {
    NSAppearance *appearance = [view effectiveAppearance];

    if (appearance != nil)
        [appearance performAsCurrentDrawingAppearance: draw];
    else
        draw();
}

static char backgroundColorKey;

static BOOL overridesDrawRect(NSView *view) {
    static IMP plainDrawRect;
    if (plainDrawRect == NULL)
        plainDrawRect = [NSView instanceMethodForSelector: @selector(drawRect:)];

    return [[view class] instanceMethodForSelector: @selector(drawRect:)] != plainDrawRect;
}

// QUIRK: NSView itself answers -setBackgroundColor: and -backgroundColor, which the public NSView.h
// does not declare. The getter returns the colour that was set, and nil clears it. The colour, with its
// alpha, is painted over the bounds of a view that does not override -drawRect:, with or without a layer,
// and under the -drawRect: output of a layer-backed view that does. A view that overrides -drawRect:
// and has no layer does not paint it. -isOpaque stays NO.
// Evidence: black-box observation on macOS 27.2.1 (26B131, arm64), tier 2: a plain NSView, an
// NSControl and an NSBox's content view respond to both and return the same colour object; pixels
// drawn with -cacheDisplayInRect:toBitmapImageRep: show the painting described above.
// Test: appkit-view-background-color.m
static void paintBackgroundColor(NSView *view, NSRect rect) {
    NSColor *color = objc_getAssociatedObject(view, &backgroundColorKey);

    if (color == nil || (overridesDrawRect(view) && view->_layer == nil && ![view wantsLayer]))
        return;

    [color set];
    NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
}

// The view's own content: its background colour, then -drawRect:.
static void drawContent(NSView *view, NSRect rect) {
    drawInAppearance(view, ^{
        paintBackgroundColor(view, rect);
        [view drawRect: rect];
    });
}

// Darling's SwiftUI clips a view and its subviews to a shape
// (_darlingClippingPath, _darlingClippingEvenOdd) or an alpha mask (_darlingAlphaMaskImage,
// _darlingAlphaMaskBounds). A display pass hands masks a token, so a mask is made once per pass
// however many descendants focus under it. A child displayed by its parent's pass shares it; any
// other display call, including one an override makes before calling super, starts its own.
static __thread NSObject *maskDisplayPass;
static __thread NSView *maskDisplayExpectedReceiver;

static CGImageRef alphaMaskImage(NSView *view) {
    SEL scoped = NSSelectorFromString(@"_darlingAlphaMaskImageForDisplayPass:");
    if (maskDisplayPass != nil && [view respondsToSelector: scoped]) {
        CGImageRef (*getMask)(id, SEL, NSObject *) = (void *) [view methodForSelector: scoped];
        return getMask(view, scoped, maskDisplayPass);
    }

    SEL selector = NSSelectorFromString(@"_darlingAlphaMaskImage");
    CGImageRef (*getMask)(id, SEL) = (void *) [view methodForSelector: selector];
    return getMask(view, selector);
}

// Clips the port, which is in target's coordinates, to the shape and mask of shaped.
static void clipToViewShape(NSView *shaped, NSView *target, CGContextRef port) {
    SEL pathSelector = NSSelectorFromString(@"_darlingClippingPath");
    SEL ruleSelector = NSSelectorFromString(@"_darlingClippingEvenOdd");
    SEL maskSelector = NSSelectorFromString(@"_darlingAlphaMaskImage");
    SEL boundsSelector = NSSelectorFromString(@"_darlingAlphaMaskBounds");
    BOOL hasPath = [shaped respondsToSelector: pathSelector];
    BOOL hasMask = [shaped respondsToSelector: maskSelector] && [shaped respondsToSelector: boundsSelector];

    if (!hasPath && !hasMask)
        return;

    CGAffineTransform saved = CGContextGetCTM(port);
    if (shaped != target)
        CGContextConcatCTM(port, CGAffineTransformConcat([shaped transformToWindow], [target transformFromWindow]));

    if (hasPath) {
        CGPathRef (*getPath)(id, SEL) = (void *) [shaped methodForSelector: pathSelector];
        CGPathRef path = getPath(shaped, pathSelector);
        if (path != NULL) {
            BOOL (*getRule)(id, SEL) = (void *) [shaped methodForSelector: ruleSelector];
            CGContextAddPath(port, path);
            if ([shaped respondsToSelector: ruleSelector] && getRule(shaped, ruleSelector))
                CGContextEOClip(port);
            else
                CGContextClip(port);
        }
    }

    if (hasMask) {
        NSRect (*getBounds)(id, SEL) = (void *) [shaped methodForSelector: boundsSelector];
        CGImageRef mask = alphaMaskImage(shaped);
        if (mask == NULL)
            CGContextClipToRect(port, CGRectZero);
        else
            CGContextClipToMask(port, getBounds(shaped, boundsSelector), mask);
    }

    CGContextSetCTM(port, saved);
}

// A SwiftUI group (a shadow) keeps its subviews for layout and events but
// paints them as one image (_darlingRenderedSubtreeImage), which may reach outside its bounds
// (_darlingRenderedSubtreeBounds). A change inside the group repaints the whole image.
static BOOL hasRenderedSubtree(NSView *view) {
    return [view respondsToSelector: NSSelectorFromString(@"_darlingRenderedSubtreeImage")] &&
           [view respondsToSelector: NSSelectorFromString(@"_darlingRenderedSubtreeBounds")];
}

static NSView *renderedAncestor(NSView *view) {
    for (NSView *ancestor = [view superview]; ancestor != nil; ancestor = [ancestor superview]) {
        if (hasRenderedSubtree(ancestor))
            return ancestor;
    }
    return nil;
}

static NSRect renderedPaintBounds(NSView *view) {
    if (!hasRenderedSubtree(view))
        return [view bounds];

    SEL selector = NSSelectorFromString(@"_darlingRenderedSubtreeBounds");
    NSRect (*getBounds)(id, SEL) = (void *) [view methodForSelector: selector];
    return getBounds(view, selector);
}

// The visible rect, grown to the paint bounds of a group that draws outside its bounds.
static NSRect renderedVisibleRect(NSView *view) {
    if (!hasRenderedSubtree(view))
        return [view visibleRect];
    if ([view isHiddenOrHasHiddenAncestor])
        return NSZeroRect;

    NSRect result = [view clipsToBounds] ? [view bounds] : renderedPaintBounds(view);
    for (NSView *ancestor = [view superview]; ancestor != nil; ancestor = [ancestor superview]) {
        if ([ancestor clipsToBounds])
            result = NSIntersectionRect(result, [view convertRect: [ancestor bounds] fromView: ancestor]);
    }
    return result;
}

static void invalidateRenderedAncestor(NSView *view) {
    NSView *group = renderedAncestor(view);
    if (group == nil && hasRenderedSubtree(view))
        group = view;
    if (group == nil)
        return;

    if (group != view)
        [group setNeedsDisplay: YES];
    NSView *parent = [group superview];
    if (parent != nil)
        [parent setNeedsDisplayInRect: [group convertRect: renderedPaintBounds(group) toView: parent]];
}

static void clearRenderedSubtreeDamage(NSView *view) {
    [view setNeedsDisplay: NO];
    for (NSView *child in [view subviews])
        clearRenderedSubtreeDamage(child);
}

// Draws the group's image in place of the view and its subviews; NO when the view is no group.
static BOOL drawRenderedSubtree(NSView *view, CGContextRef port) {
    if (!hasRenderedSubtree(view))
        return NO;

    SEL selector = NSSelectorFromString(@"_darlingRenderedSubtreeImage");
    CGImageRef (*getImage)(id, SEL) = (void *) [view methodForSelector: selector];
    CGImageRef image = getImage(view, selector);
    if (image != NULL) {
        CGContextDrawImage(port, renderedPaintBounds(view), image);
        clearRenderedSubtreeDamage(view);
    }
    return YES;
}

static void displayScheduledChild(NSView *child, NSRect rect) {
    NSView *previous = maskDisplayExpectedReceiver;
    SEL selector = @selector(displayRectIgnoringOpacity:);
    IMP inherited = class_getMethodImplementation([NSView class], selector);

    maskDisplayExpectedReceiver = [child methodForSelector: selector] == inherited ? child : nil;
    @try {
        [child displayRectIgnoringOpacity: rect];
    } @finally {
        maskDisplayExpectedReceiver = previous;
    }
}

// A -wantsUpdateLayer view is drawn by its backing layer, which it gets even when it does
// not want a layer, after -updateLayer; its -drawRect: is not called and the layer's opacity applies.
// Evidence: macOS (Pomlet docs/appkit-clipping-archives.md, tests/appkit/UpdateLayerDisplay.m, 12d190f84).
static BOOL drawsThroughUpdatedLayer(NSView *view) {
    return [view wantsUpdateLayer] && !hasRenderedSubtree(view);
}

// The view in -updateLayer and the rect being drawn, which -displayLayer: draws its content into
static NSView *viewUpdatingLayer;
static NSRect updatingLayerRect;

static void updateLayerDrawing(NSView *view, NSRect rect) {
    NSView *previousView = viewUpdatingLayer;
    NSRect previousRect = updatingLayerRect;

    viewUpdatingLayer = view;
    updatingLayerRect = rect;
    @try {
        drawInAppearance(view, ^{
            [view updateLayer];
            [view _drawContentOverUpdatedLayer];
        });
    } @finally {
        viewUpdatingLayer = previousView;
        updatingLayerRect = previousRect;
    }
}

static void drawUpdatedLayer(NSView *view, CGContextRef port) {
    if (view->_layer == nil)
        [view _createLayersInTreeIfNeeded];
    updateLayerDrawing(view, [view bounds]);

    NSMutableArray *subviewLayers = [NSMutableArray array];
    for (NSView *child in [view subviews])
        if ([child layer] != nil)
            [subviewLayers addObject: [child layer]];
    [view->_layer _darlingRenderInContext: port rootOpacity: 1 excludingLayers: subviewLayers];
}

// The part of rect, in the view's coordinates, where a subview may paint: a view that does not clip to its
// bounds lets its subviews paint outside them, and so does a rendered group within its paint bounds.
static NSRect childPaintRect(NSView *child, NSRect rect) {
    if ([child clipsToBounds] || hasRenderedSubtree(child))
        return NSIntersectionRect(rect, renderedPaintBounds(child));
    return rect;
}

// Draws the view and its visible subviews, in their own coordinates, into the
// current CGContext. The context's origin is the view's bounds origin.
static void drawViewTreeInContext(NSView *view, CGContextRef port, NSRect rect) {
    CGContextSaveGState(port);
    clipToViewShape(view, view, port);
    if (drawRenderedSubtree(view, port)) {
        CGContextRestoreGState(port);
        return;
    }

    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithGraphicsPort: port flipped: [view isFlipped]];
    NSRect own = NSIntersectionRect(rect, [view bounds]);

    // An updated layer is configured even where nothing of it shows
    if (!NSIsEmptyRect(own) || drawsThroughUpdatedLayer(view)) {
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: context];
        CGContextSaveGState(port);
        CGContextClipToRect(port, own);
        if (drawsThroughUpdatedLayer(view))
            drawUpdatedLayer(view, port);
        else
            drawContent(view, own);
        CGContextRestoreGState(port);
        [NSGraphicsContext restoreGraphicsState];
    }

    for (NSView *child in [view subviews]) {
        if ([child isHidden])
            continue;
        NSRect childRect = childPaintRect(child, [view convertRect: rect toView: child]);

        if (NSIsEmptyRect(childRect))
            continue;

        NSRect frame = [child frame];

        CGContextSaveGState(port);
        CGContextTranslateCTM(port, frame.origin.x, frame.origin.y);
        if ([child isFlipped] != [view isFlipped]) {
            CGContextTranslateCTM(port, 0, frame.size.height);
            CGContextScaleCTM(port, 1, -1);
        }
        CGContextTranslateCTM(port, -[child bounds].origin.x, -[child bounds].origin.y);
        // A partly transparent view and its subviews are drawn together, then blended once.
        if (drawsThroughUpdatedLayer(child) && [child layer] == nil)
            [child _createLayersInTreeIfNeeded];
        CGFloat alpha = drawsThroughUpdatedLayer(child) ? [[child layer] opacity] : [child alphaValue];
        if (alpha < 1) {
            CGContextSetAlpha(port, alpha);
            CGContextBeginTransparencyLayer(port, NULL);
        }
        drawViewTreeInContext(child, port, childRect);
        if (alpha < 1)
            CGContextEndTransparencyLayer(port);
        CGContextRestoreGState(port);
    }

    if (anySubviewShowsFocusRing(view)) {
        CGContextSaveGState(port);
        CGContextClipToRect(port, rect);
        drawSubviewFocusRings(view, port);
        CGContextRestoreGState(port);
    }
    CGContextRestoreGState(port);
}

// Renders the view hierarchy with the view's own drawing methods. Layer
// content, and anything that draws through the window's graphics context
// instead of the current one, is not captured.
- (void) cacheDisplayInRect: (NSRect) rect
           toBitmapImageRep: (NSBitmapImageRep *) imageRep
{
    rect = NSIntersectionRect(rect, [self bounds]);
    if (imageRep == nil || NSIsEmptyRect(rect))
        return;

    NSGraphicsContext *bitmapContext = [NSGraphicsContext graphicsContextWithBitmapImageRep: imageRep];
    CGContextRef port = [bitmapContext graphicsPort];

    if (port == NULL)
        return;

    CGFloat scaleX = (CGFloat) [imageRep pixelsWide] / NSWidth(rect);
    CGFloat scaleY = (CGFloat) [imageRep pixelsHigh] / NSHeight(rect);

    CGContextSaveGState(port);
    CGContextClearRect(port, CGRectMake(0, 0, [imageRep pixelsWide], [imageRep pixelsHigh]));
    CGContextScaleCTM(port, scaleX, scaleY);
    if ([self isFlipped]) {
        CGContextTranslateCTM(port, 0, NSHeight(rect));
        CGContextScaleCTM(port, 1, -1);
    }
    CGContextTranslateCTM(port, -rect.origin.x, -rect.origin.y);
    drawViewTreeInContext(self, port, rect);
    CGContextRestoreGState(port);
}

- (BOOL) isHidden {
    return NS_EXTRA(NSView, self)->_isHidden;
}

// Sends -viewDidHide or -viewDidUnhide to a view whose hidden state, its own
// or inherited, changed, and to the subviews that inherit it, superviews
// before their subviews. A subview that is hidden itself does not change.
// The subviews that inherit the change are chosen before the callback, so one the callback
// hides is still told once. Evidence: consistent with the rule above (Pomlet tests/appkit/EffectiveVisibility.m).
static void sendHiddenStateChange(NSView *view, BOOL hidden) {
    NSMutableArray *inheriting = [NSMutableArray array];

    for (NSView *subview in view->_subviews)
        if (!NS_EXTRA(NSView, subview)->_isHidden)
            [inheriting addObject: subview];

    if (hidden)
        [view viewDidHide];
    else
        [view viewDidUnhide];

    for (NSView *subview in inheriting)
        sendHiddenStateChange(subview, hidden);
}

- (BOOL) isHiddenOrHasHiddenAncestor {
    return NS_EXTRA(NSView, self)->_isHidden || [_superview isHiddenOrHasHiddenAncestor];
}

- (void) setHidden: (BOOL) flag {
    flag = flag ? YES : NO;

    if (NS_EXTRA(NSView, self)->_isHidden != flag) {
        BOOL wasHidden = [self isHiddenOrHasHiddenAncestor];
        NSArray *appearance = [NSViewController
                _appearanceTransitionsUnder: self
                                     window: _window
                              windowVisible: [_window _isShownForViewAppearance]
                              rootSuperview: _superview
                              useRootHidden: YES
                                 rootHidden: flag];
        [NSViewController _willPerformAppearanceTransitions: appearance];
        invalidateTransform(self);
        if ((NS_EXTRA(NSView, self)->_isHidden = flag)) {
            id view = [_window firstResponder];

            if ([view isKindOfClass: [NSView class]])
                for (; view; view = [view superview]) {
                    if (self == view) {
                        [_window makeFirstResponder: [self nextValidKeyView]];
                        break;
                    }
                }
        }

        [self _updateLayerVisibility];
        // Only where the view is shows or hides something.
        [[self superview] setNeedsDisplayInRect: [self convertRect: renderedPaintBounds(self) toView: [self superview]]];

        // The view and the subviews that inherit its state are told when
        // it changes: not when a hidden ancestor keeps them hidden anyway
        // (black-box observation on macOS 26.7.3).
        BOOL hidden = [self isHiddenOrHasHiddenAncestor];
        if (hidden != wasHidden)
            sendHiddenStateChange(self, hidden);
        [NSViewController _didPerformAppearanceTransitions: appearance];
    }
}

- (void) viewDidHide {
    // do nothing?
}

- (void) viewDidUnhide {
    // do nothing?
}

- (BOOL) canBecomeKeyView {
    return [self acceptsFirstResponder] && ![self isHiddenOrHasHiddenAncestor];
}

// Cocoa does that for views, despite the "The default implementation returns
// NO" from the documentation
- (BOOL) needsPanelToBecomeKey {
    return [self acceptsFirstResponder];
}

- (NSView *) nextKeyView {
    return NS_EXTRA(NSView, self)->_nextKeyView;
}

- (NSView *) nextValidKeyView {
    NSView *result = [self nextKeyView];

    while (result != nil && ![result canBecomeKeyView]) {
        // prevent an infinite loop
        if (result == self)
            return nil;

        result = [result nextKeyView];
    }

    return result;
}

- (NSView *) previousKeyView {
    return NS_EXTRA(NSView, self)->_previousKeyView;
}

- (NSView *) previousValidKeyView {
    NSView *result = [self previousKeyView];

    while (result != nil && ![result canBecomeKeyView]) {
        // prevent an infinite loop
        if (result == self)
            return nil;
        result = [result previousKeyView];
    }

    return result;
}

- (NSMenu *) menu {
    return NS_EXTRA(NSView, self)->_menu;
}

- (NSMenu *) menuForEvent: (NSEvent *) event {
    NSMenu *result = [self menu];

    if (result == nil) {
        result = [[self class] defaultMenu];

        if (result) {
            NSArray *itemArray = [result itemArray];
            int i, count = [itemArray count];
            for (i = 0; i < count; i++) {
                NSMenuItem *item = [itemArray objectAtIndex: i];
                [item setTarget: self];
            }
        }
    }

    return result;
}

// The item whose view is this view or one of its superviews, while that view is shown in its menu.
- (NSMenuItem *) enclosingMenuItem {
    for (NSView *view = self; [view superview] != nil; view = [view superview]) {
        NSView *superview = [view superview];

        if ([superview isKindOfClass: [NSMenuView class]])
            for (NSMenuItem *item in [[superview menu] itemArray])
                if ([item view] == view)
                    return item;
    }
    return nil;
}

- (NSString *) toolTip {
    NSUInteger i, count = [NS_EXTRA(NSView, self)->_trackingAreas count];
    NSString *toolTip = nil;

    // In case there's more than one ToolTip the behavior
    // is undocumented. Return the first one.
    for (i = 0; i < count; i++) {
        NSTrackingArea *area = [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: i];

        if ([area _isToolTip] == YES) {
            toolTip = [area owner];
            break;
        }
    }

    return toolTip;
}

- viewWithTag: (NSInteger) tag {
    int i, count = [_subviews count];

    if (NS_EXTRA(NSView, self)->_tag == tag)
        return self;

    for (i = 0; i < count; i++) {
        NSView *view = [[_subviews objectAtIndex: i] viewWithTag: tag];

        if (view != nil)
            return view;
    }

    return nil;
}

- (NSView *) hitTest: (NSPoint) point {
    if (NS_EXTRA(NSView, self)->_isHidden) {
        return nil;
    }

    point = [self convertPoint: point fromView: [self superview]];

    // Only the view's own area counts, not what its ancestors leave visible, so a
    // superview that passes points on reaches subviews beyond its bounds.
    // Evidence: Pomlet tests/appkit/HitTestOwnArea.m.
    if (NSMouseInRect(point, [self bounds], [self isFlipped]) == NO) {
        return nil;
    } else {
        // Subviews are ordered back to front so we need to go
        // front to back in order to hit test correctly.
        NSArray *subviews = [self subviews];
        int count = [subviews count];

        while (--count >= 0) {
            NSView *check = [subviews objectAtIndex: count];
            NSView *hit = [check hitTest: point];

            if (hit != nil) {
                return hit;
            }
        }
    }
    return self;
}

// The transform from the coordinates of one view to those of another. A nil view stands for the
// window's base coordinates: those of the window's background view or, out of a window, those the
// topmost superview's frame is in.
static CGAffineTransform conversionTransform(NSView *from, NSView *to) {
    CGAffineTransform toWindow = from != nil ? [from transformToWindow] : CGAffineTransformIdentity;
    CGAffineTransform fromWindow = to != nil ? [to transformFromWindow] : CGAffineTransformIdentity;

    return CGAffineTransformConcat(toWindow, fromWindow);
}

// A converted size has no sign, also through a flip or for a negative size.
// Evidence: macOS (Pomlet tests/appkit/DetachedConversion.m).
static NSSize convertSize(NSSize size, CGAffineTransform transform) {
    size = CGSizeApplyAffineTransform(size, transform);
    return NSMakeSize(fabs(size.width), fabs(size.height));
}

- (NSPoint) convertPoint: (NSPoint) point fromView: (NSView *) viewOrNil {
    NSView *fromView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];

    return CGPointApplyAffineTransform(point, conversionTransform(fromView, self));
}

- (NSPoint) convertPoint: (NSPoint) point toView: (NSView *) viewOrNil {
    NSView *toView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];

    return CGPointApplyAffineTransform(point, conversionTransform(self, toView));
}

- (NSSize) convertSize: (NSSize) size fromView: (NSView *) viewOrNil {
    NSView *fromView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];

    return convertSize(size, conversionTransform(fromView, self));
}

- (NSSize) convertSize: (NSSize) size toView: (NSView *) viewOrNil {
    NSView *toView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];

    return convertSize(size, conversionTransform(self, toView));
}

- (NSRect) convertRect: (NSRect) rect fromView: (NSView *) viewOrNil {
    NSView *fromView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform transform = conversionTransform(fromView, self);
    NSPoint point1 = CGPointApplyAffineTransform(rect.origin, transform);
    NSPoint point2 = CGPointApplyAffineTransform(
            NSMakePoint(NSMaxX(rect), NSMaxY(rect)), transform);
    if (point2.y < point1.y) {
        CGFloat temp = point2.y;
        point2.y = point1.y;
        point1.y = temp;
    }

    return NSMakeRect(point1.x, point1.y, point2.x - point1.x,
                      point2.y - point1.y);
}

- (NSRect) convertRect: (NSRect) rect toView: (NSView *) viewOrNil {
    NSView *toView =
            (viewOrNil != nil) ? viewOrNil : [[self window] _backgroundView];
    CGAffineTransform transform = conversionTransform(self, toView);
    NSPoint point1 = CGPointApplyAffineTransform(rect.origin, transform);
    NSPoint point2 = CGPointApplyAffineTransform(
            NSMakePoint(NSMaxX(rect), NSMaxY(rect)), transform);
    if (point2.y < point1.y) {
        CGFloat temp = point2.y;
        point2.y = point1.y;
        point1.y = temp;
    }

    return NSMakeRect(point1.x, point1.y, point2.x - point1.x,
                      point2.y - point1.y);
}

- (NSRect) centerScanRect: (NSRect) rect {
    CGFloat minx = floor(NSMinX(rect) + 0.5);
    CGFloat miny = floor(NSMinY(rect) + 0.5);
    CGFloat maxx = floor(NSMaxX(rect) + 0.5);
    CGFloat maxy = floor(NSMaxY(rect) + 0.5);

    return NSMakeRect(minx, miny, maxx - minx, maxy - miny);
}

// inwardBit is the axis option's NSAlign...Inward bit; Outward and Nearest are 8 and 16 bits higher.
static CGFloat alignValue(CGFloat value, NSAlignmentOptions options,
                          NSAlignmentOptions inwardBit, BOOL isMinEdge)
{
    if (options & (inwardBit << 16))
        return round(value);
    if (options & inwardBit)
        return isMinEdge ? ceil(value) : floor(value);
    if (options & (inwardBit << 8))
        return isMinEdge ? floor(value) : ceil(value);
    return value;
}

static void alignAxis(CGFloat *origin, CGFloat *length, NSAlignmentOptions options,
                      NSAlignmentOptions minBit, NSAlignmentOptions maxBit,
                      NSAlignmentOptions sizeBit)
{
    const NSAlignmentOptions anyForm = 1 | (1 << 8) | (1 << 16);
    CGFloat min = alignValue(*origin, options, minBit, YES);
    CGFloat max = alignValue(*origin + *length, options, maxBit, NO);
    if (options & (sizeBit * anyForm)) {
        CGFloat size = alignValue(*length, options, sizeBit, NO);
        if ((options & (maxBit * anyForm)) && !(options & (minBit * anyForm)))
            min = max - size;
        else
            max = min + size;
    }
    *origin = min;
    *length = max - min;
}

// Aligns each edge of a rect, given in a space whose unit is one backing
// pixel, as the alignment options ask. Shared with NSWindow.
NSRect _NSAlignRectToPixelGrid(NSRect rect, NSAlignmentOptions options) {
    alignAxis(&rect.origin.x, &rect.size.width, options, NSAlignMinXInward,
              NSAlignMaxXInward, NSAlignWidthInward);
    alignAxis(&rect.origin.y, &rect.size.height, options, NSAlignMinYInward,
              NSAlignMaxYInward, NSAlignHeightInward);
    return rect;
}

// An opaque view's backing store on macOS has no alpha channel (CALayer's opaque property), so what the
// view draws covers what lies beneath it, such as an OpenGL drawable below the window, even where it
// drew translucently: such pixels show as if drawn over black. Only windows with a drawable below them
// need this: elsewhere the shared window backing already holds what the views beneath drew, which an
// opaque view that leaves its area unpainted must not black out (tests/appkit-opaque-view-draws-nothing.m).
static void makeDrawingOpaque(CGContextRef context, NSRect rect) {
    CGContextSaveGState(context);
    CGContextSetBlendMode(context, kCGBlendModeDestinationOver);
    CGContextSetGrayFillColor(context, 0, 1);
    CGContextFillRect(context, rect);
    CGContextRestoreGState(context);
}

// No list means nothing is known beyond the rect being displayed. Clipping to no rects
// leaves the clip alone, so an empty list clips to an empty rect.
static void clipToRectsBeingDrawn(CGContextRef port, const NSRect *rects, NSInteger count) {
    if (rects == NULL)
        return;
    if (count == 0)
        CGContextClipToRect(port, CGRectZero);
    else
        CGContextClipToRects(port, rects, count);
}

// Cocotron's backing store has one pixel per point in window coordinates. Without a window
// there is no backing store, so align in view coordinates.
- (NSRect) backingAlignedRect: (NSRect) rect options: (NSAlignmentOptions) options {
    BOOL inWindow = ([self window] != nil);
    NSRect base = inWindow ? [self convertRect: rect toView: nil] : rect;
    // A flipped view's min-Y edge is the max-Y edge in window coordinates.
    BOOL swapY = inWindow && [self isFlipped];
    alignAxis(&base.origin.x, &base.size.width, options, NSAlignMinXInward,
              NSAlignMaxXInward, NSAlignWidthInward);
    alignAxis(&base.origin.y, &base.size.height, options,
              swapY ? NSAlignMaxYInward : NSAlignMinYInward,
              swapY ? NSAlignMinYInward : NSAlignMaxYInward, NSAlignHeightInward);
    return inWindow ? [self convertRect: base fromView: nil] : base;
}

// The frame of the native window that hosts a root layer, in window coordinates. A view's own frame is in
// its superview's coordinates, which are the same only for the window's content view.
static NSRect layerContextFrame(NSView *self) {
    NSRect frame = self->_frame;

    if (self->_superview != nil)
        frame = [self->_superview convertRect: frame toView: nil];

    return frame;
}

// The context is cleared before it is invalidated and released, so that nothing
// it calls back into on the way out sees it as this view's context.
static void retireLayerContext(NSView *self) {
    CALayerContext *context = NS_EXTRA(NSView, self)->_layerContext;

    NS_EXTRA(NSView, self)->_layerContext = nil;
    [context invalidate];
    [context release];
}

// The view whose layer is the root of the layer tree that the view's layer is in.
static NSView *layerTreeRoot(NSView *view) {
    while (view->_superview != nil && [view->_layer superlayer] != nil &&
           [view->_layer superlayer] == [view->_superview layer])
        view = view->_superview;
    return view;
}

// The root view of the software layer tree that the view's layer is in, or nil.
static NSView *softwareLayerRoot(NSView *view) {
    if (view->_layer == nil)
        return nil;

    view = layerTreeRoot(view);
    return [NS_EXTRA(NSView, view)->_layerContext isSoftware] ? view : nil;
}

static BOOL layerDrawsThroughGL(CALayer *layer) {
    static Class metalLayer, openGLLayer;
    if (metalLayer == Nil) {
        metalLayer = NSClassFromString(@"CAMetalLayer");
        openGLLayer = NSClassFromString(@"CAOpenGLLayer");
    }

    if ([layer isKindOfClass: metalLayer] || [layer isKindOfClass: openGLLayer])
        return YES;
    for (CALayer *sublayer in [layer sublayers])
        if (layerDrawsThroughGL(sublayer))
            return YES;
    return NO;
}

static BOOL viewTreeHostsLayer(NSView *view) {
    if (NS_EXTRA(NSView, view)->_layerIsHosted)
        return YES;
    for (NSView *child in view->_subviews)
        if (child->_layer != nil && [child->_layer superlayer] == view->_layer && viewTreeHostsLayer(child))
            return YES;
    return NO;
}

// A layer tree is drawn into the window's own bitmap, by a software
// CALayerContext, unless it has content that only the GL renderer draws: a layer that a view hosts
// (set with -setLayer:), or a Metal or OpenGL layer. Such a tree keeps a native child window over
// the window, as before. Layer-backed views otherwise get no child window: GL child windows of
// backing layers showed as black rectangles over the content and its pop-ups, and a -wantsUpdateLayer
// view needs none.
// QUIRK: a tree is checked when its root gets its context and when a layer joins it; one that gains
// GL content in other ways (a sublayer added by the application) stays software and does not show
// that content. A tree that loses its GL content keeps the GL renderer, which draws all of it.
static BOOL layerTreeIsSoftware(NSView *view) {
    return !viewTreeHostsLayer(view) && !layerDrawsThroughGL(view->_layer);
}

// A layer that joined the tree of a software root may need the GL renderer.
static void layerTreeChanged(NSView *view) {
    NSView *root = layerTreeRoot(view);

    if (root != view && [NS_EXTRA(NSView, root)->_layerContext isSoftware] && !layerTreeIsSoftware(view))
        [root _createLayerContextIfNeeded];
}

// Draws the tree of a software root into the window's bitmap over the rects
// being drawn within rect (in the root's coordinates), onto what the views under the root drew there.
// The root layer's coordinates are the view's own (see configureLayerPosition()).
static void drawSoftwareLayerTree(NSView *self, NSRect rect) {
    CGContextRef port = [[self->_window graphicsContext] graphicsPort];

    if (port == NULL)
        return;

    const NSRect *rects;
    NSInteger rectsCount;
    [self getRectsBeingDrawn: &rects count: &rectsCount];

    CGContextSaveGState(port);
    CGContextResetClip(port);
    CGContextSetCTM(port, [self transformToWindow]);
    CGContextClipToRect(port, rect);
    clipToRectsBeingDrawn(port, rects, rectsCount);
    [NS_EXTRA(NSView, self)->_layerContext renderInContext: port atTime: CACurrentMediaTime()];
    CGContextRestoreGState(port);
}

// A view controller is in the responder chain between its view and the view's superview
// (documented since macOS 10.10).
static void linkResponders(NSView *self) {
    NSViewController *controller = NS_EXTRA(NSView, self)->_viewController;

    if (controller != nil) {
        [controller setNextResponder: self->_superview];
        [self setNextResponder: controller];
    } else {
        [self setNextResponder: self->_superview];
    }
}

// Something a layout pass reads changed (a frame, a constraint, an intrinsic size, the view tree): the
// next display cycle lays the window out again.
static void layoutInputsChanged(NSView *self) {
    DarlingLayoutWindowInputsChanged(self->_window);
    [self->_window setViewsNeedDisplay: YES];
}

// The geometry of a view that is in no view tree (no window, superview or subviews) takes part in
// no other view's layout; a scroll view resizes its removed scrollers, for one. Its own -layout
// still runs when it is laid out, as its needsLayout is set.
static BOOL geometryIsLayoutInput(NSView *self) {
    if (DarlingLayoutIsPlacing(self))
        return NO;
    return self->_window != nil || self->_superview != nil || [self->_subviews count] != 0;
}

// Moves the native windows of the root layers in a view's subtree after the view moved or resized, since their
// frames are in window coordinates.
static void updateLayerContextFrames(NSView *self) {
    [NS_EXTRA(NSView, self)->_layerContext setFrame: layerContextFrame(self)];

    for (NSView *child in self->_subviews)
        updateLayerContextFrames(child);
}

// Stores a new frame and lays out the subviews, without posting
// NSViewFrameDidChangeNotification. Returns whether the frame changed.
static BOOL applyFrame(NSView *self, NSRect frame) {
    if (NSEqualRects(self->_frame, frame))
        return NO;

    NSSize oldSize = self->_bounds.size;
    BOOL wasWhollyVisible = NSEqualRects(renderedVisibleRect(self), self->_bounds);

    // QUIRK: a change of the frame size marks the view as needing layout, whether the new size came
    // from the constraint solver, autoresizing or a direct call, and also outside of a window.
    // Not documented. Evidence: black-box observation on macOS 10.14.4 (tier 2): needsLayout is
    // YES after -setFrameSize: of a settled view with and without a window, and -layout of a view
    // is called after constraints change its size.
    // Test: tests/appkit-layout-repeat-passes.m (frame size change sets needsLayout)
    BOOL resized = !NSEqualSizes(self->_frame.size, frame.size);
    if (resized)
        NS_EXTRA(NSView, self)->_needsLayout = YES;
    // An animation that moves plain autoresizing views lays nothing out again.
    if (geometryIsLayoutInput(self)) {
        if (resized || DarlingLayoutPlacementMatters(self))
            layoutInputsChanged(self);
        else
            [self->_window setViewsNeedDisplay: YES];
    }

    if (self->_bounds.size.width == 0 || self->_bounds.size.height == 0) {
        // No valid current bounds value - just update it to use the frame size
        self->_bounds.size = frame.size;
    } else {
        // Get the bounds->frame transform
        CGAffineTransform transform = concatViewTransform(
                CGAffineTransformIdentity, self, nil, YES, NO);
        // ... and invert it so we can get the new bounds size from the new
        // frame size
        transform = CGAffineTransformInvert(transform);

        self->_bounds.size =
                CGSizeApplyAffineTransform(frame.size, transform);
    }
    self->_frame = frame;

    // Subviews resized below may convert their frames to window coordinates,
    // so they must see this view's new transform, and its layer the new
    // geometry.
    invalidateTransform(self);
    configureLayerGeometry(self);

    [self->_window invalidateCursorRectsForView: self]; // this also
                                                        // invalidates
                                                        // tracking areas

    // Only a size change resizes the subviews. Evidence: Apple, autoresizesSubviews: the view
    // applies the autoresizing behavior to its subviews "when its frame size changes"; macOS (Pomlet
    // tests/appkit/ViewFrameDispatch.m, 8c2c77c16).
    if (resized && NS_EXTRA(NSView, self)->_autoresizesSubviews) {
        [self resizeSubviewsWithOldSize: oldSize];
    }

    updateLayerContextFrames(self);

    invalidateTransform(self);

    // QUIRK: a frame change marks both the view and its superview as needing display; a call that
    // leaves the frame as it is marks neither. Not documented. Evidence: black-box observation on
    // Mac OS X 10.14.4 (tier 2, MAC-EVIDENCE "setFrame: marks views for display"). macOS 26.7.3
    // keeps both flags clear because every view is layer-backed there, but the window shows the
    // view redrawn at its new size on both. The software window backing needs the repaint,
    // otherwise a view that layout resizes keeps the pixels of its old size.
    // Test: tests/appkit-view-set-frame-needs-display.m
    // A view of a software layer tree that only moves, wholly visible before and after, keeps what it and its
    // subviews drew in their layers, as layer-backed views do on macOS: the layer moves with the view and
    // the tree's root only composes the tree again. Test: tests/appkit/LayerMoveComposes.m
    NSView *root = resized ? nil : softwareLayerRoot(self);
    if (root != nil && root != self && softwareLayerRoot(self->_superview) == root && wasWhollyVisible &&
        NSEqualRects(renderedVisibleRect(self), self->_bounds)) {
        [root layerContextNeedsDisplay: NS_EXTRA(NSView, root)->_layerContext];
        return YES;
    }

    [self setNeedsDisplay: YES];
    [self->_superview setNeedsDisplay: YES];
    return YES;
}

static void postFrameChange(NSView *self) {
    if (NS_EXTRA(NSView, self)->_postsNotificationOnFrameChange && NS_EXTRA(NSView, self)->_frameChangeDepth == 0)
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSViewFrameDidChangeNotification
                              object: self];
}

- (void) setFrame: (NSRect) frame {
    // QUIRK: -setFrame: sends -setFrameOrigin: and then -setFrameSize: with
    // the new values, also when the frame does not change, so a subclass
    // overriding either sees every frame change. One
    // NSViewFrameDidChangeNotification is posted, and only when the frame
    // changed. Not documented. Evidence: black-box observation on macOS
    // 27.0.1 arm64 (tier 2) of an NSView subclass overriding both setters,
    // with the origin, the size, both or neither changed.
    // Test: appkit_view_window_macos_defaults.m (setFrame: QUIRK).
    // The notification comes from the setter that finishes the change: -setFrameOrigin: when the
    // size stays, else -setFrameSize:, before a subclass's override of it continues. Evidence: macOS (Pomlet
    // tests/appkit/ViewFrameDispatch.m, 8c2c77c16).
    BOOL resizing = !NSEqualSizes(_frame.size, frame.size);

    if (resizing)
        NS_EXTRA(NSView, self)->_frameChangeDepth++;
    @try {
        [self setFrameOrigin: frame.origin];
    } @finally {
        if (resizing)
            NS_EXTRA(NSView, self)->_frameChangeDepth--;
    }
    [self setFrameSize: frame.size];
}

- (void) setFrameSize: (NSSize) size {
    NSRect frame = _frame;

    frame.size = size;
    if (applyFrame(self, frame))
        postFrameChange(self);
}

- (void) setFrameOrigin: (NSPoint) origin {
    NSRect frame = _frame;

    frame.origin = origin;
    if (applyFrame(self, frame))
        postFrameChange(self);
}

- (void) setFrameRotation: (CGFloat) angle {
    NSUnimplementedMethod();
}

- (void) setFrameCenterRotation: (CGFloat) angle {
    NSUnimplementedMethod();
}

- (void) setBounds: (NSRect) bounds {
    if (!NSEqualRects(bounds, _bounds)) {
        // The subviews' autoresizing follows the bounds size; scrolling (a new origin) changes
        // no layout result.
        if (!NSEqualSizes(bounds.size, _bounds.size) && geometryIsLayoutInput(self))
            layoutInputsChanged(self);
        _bounds = bounds;
        invalidateTransform(self);
        configureLayerGeometry(self);

        [_window invalidateCursorRectsForView: self]; // this also invalidates
                                                      // tracking areas

        if (NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange)
            [[NSNotificationCenter defaultCenter]
                    postNotificationName: NSViewBoundsDidChangeNotification
                                  object: self];
    }
}

- (void) setBoundsSize: (NSSize) size {
    NSRect bounds = [self bounds];

    bounds.size = size;

    [self setBounds: bounds];
}

- (void) setBoundsOrigin: (NSPoint) origin {
    NSRect bounds = [self bounds];

    bounds.origin = origin;

    [self setBounds: bounds];
}

- (void) setBoundsRotation: (CGFloat) angle {
    NSUnimplementedMethod();
}

- (void) setPostsFrameChangedNotifications: (BOOL) flag {
    NS_EXTRA(NSView, self)->_postsNotificationOnFrameChange = flag;
}

- (void) setPostsBoundsChangedNotifications: (BOOL) flag {
    NS_EXTRA(NSView, self)->_postsNotificationOnBoundsChange = flag;
}

// -[NSView _setWindow:] runs for a view and then, recursively, for each subview.
// The view controller appearance transitions of the whole subtree are worked
// out once, by the outermost call, and reported around it.
static int setWindowDepth;

// QUIRK: views that a deallocating window detaches get viewWillMoveToWindow: with nil but no
// viewDidMoveToWindow. The documentation of viewWillMoveToWindow: names window deallocation as a
// case it covers and says nothing of viewDidMoveToWindow there. Evidence: inference (tier 5);
// views that register for the notifications of their window in viewDidMoveToWindow, without
// checking that window for nil, run on macOS without being registered for all windows.
// Test: tests/appkit-window-dealloc-detaches-views.m
static int deallocDetachDepth;

- (void) _detachFromDeallocatingWindow {
    deallocDetachDepth++;
    [self _setWindow: nil];
    deallocDetachDepth--;
}

- (void) _setWindow: (NSWindow *) window {
    if (_window != window) {
        NSArray *appearance = nil;
        if (setWindowDepth == 0) {
            appearance = [NSViewController
                    _appearanceTransitionsUnder: self
                                         window: window
                                  windowVisible: [window _isShownForViewAppearance]
                                  rootSuperview: _superview
                                  useRootHidden: NO
                                     rootHidden: NO];
        }
        setWindowDepth++;

        BOOL windowRecalulatesKeyViewLoop =
                [window autorecalculatesKeyViewLoop];
        if (windowRecalulatesKeyViewLoop)
            [self setNextKeyView: nil];

        [NSViewController _willPerformAppearanceTransitions: appearance];
        [self viewWillMoveToWindow: window];
        cancelToolTipsOfView(self);

        // Both windows lay out again, and a layout recorded in the old one is out of date in the new one.
        DarlingLayoutWindowInputsChanged(_window);
        DarlingLayoutWindowInputsChanged(window);
        _window = window;
        [NSOpenGLContext _view: self movedToWindow: window];

        if (NS_EXTRA(NSView, self)->_layerContext && _window == nil) {
            [self _removeLayerFromSuperlayer];
        } else if (NS_EXTRA(NSView, self)->_layerContext) {
            if (![NS_EXTRA(NSView, self)->_layerContext isSoftware])
                [NS_EXTRA(NSView, self)->_layerContext setSubwindow: [_window _createSubWindowWithFrame: layerContextFrame(self)]];
            [self _updateLayerVisibility];
        } else if (_layer != nil && _window != nil) {
            [self _addLayerToSuperlayer];
        }

        [_subviews makeObjectsPerformSelector: _cmd withObject: window];
        NS_EXTRA(NSView, self)->_validTrackingAreas = NO;
        [_window invalidateCursorRectsForView: self]; // this also invalidates
                                                      // tracking areas

        if (windowRecalulatesKeyViewLoop)
            [_window recalculateKeyViewLoop];

        if (deallocDetachDepth == 0)
            [self viewDidMoveToWindow];

        setWindowDepth--;
        [NSViewController _didPerformAppearanceTransitions: appearance];
    }
}

- (void) _setSuperview: superview {
    if (_superview == superview)
        return;
    layoutInputsChanged(self);
    [[superview window] setViewsNeedDisplay: YES];
    if (_layer != nil)
        [self _removeLayerFromSuperlayer];
    _superview = superview;
    [self _updateLayerVisibility];
    if (_layer != nil && _superview != nil)
        [self _addLayerToSuperlayer];

    [_window invalidateCursorRectsForView: self]; // this also invalidates
                                                  // tracking areas

    linkResponders(self);
}

- (void) _insertSubview: (NSView *) view atIndex: (NSInteger) index {

    [view retain];

    // Adding a view announces the move to the new superview first. A view
    // that already has a superview, this one included, is taken out of it
    // with -willRemoveSubview: and then added again, so the hooks run in the
    // same order for a move between superviews and for a re-add.
    // QUIRK: adding a view that is already a subview of this view
    // (-addSubview:, -addSubview:positioned:relativeTo:, -replaceSubview:with:
    // with such a view) runs all four hooks even when the order does not
    // change. Not documented. Evidence: black-box observation (tier 2) on
    // macOS 10.14.4 (x86_64 and i386); macOS 26.7.3 runs them only for
    // -addSubview: that changes the order and not for the positioned
    // variant, and the older behaviour is followed. Reorders done by
    // -sortSubviewsUsingFunction:context: and -setSubviews: run none.
    // Test: tests/appkit-view-subview-hooks.m
    [view viewWillMoveToSuperview: self];

    NSView *oldSuperview = [view superview];
    BOOL wasHidden = [view isHiddenOrHasHiddenAncestor];
    if (oldSuperview == self) {
        [self willRemoveSubview: view];
        // the index refers to the subviews before the view was taken out
        NSUInteger oldIndex = [_subviews indexOfObjectIdenticalTo: view];
        [_subviews removeObjectIdenticalTo: view];
        if (index != NSNotFound && oldIndex < (NSUInteger) index)
            index--;
    } else {
        if (oldSuperview != nil) {
            [oldSuperview setNeedsDisplayInRect: [view frame]];
            [view _removeFromSuperviewSendingMoveHooks: NO];
        }

        // QUIRK: the new superview (and with it the responder chain) is in
        // place before -viewWillMoveToWindow: and -viewDidMoveToWindow: run.
        // Not documented. Evidence: black-box observation (tier 2) on macOS
        // 26.7.3 and 10.14.4. Removal clears the superview before the window
        // callbacks in the same way.
        // Test: tests/appkit-view-window-callbacks-superview.m
        [view _setSuperview: self];
        // A view moved into or out of a hidden superview is told that it was
        // hidden or shown, before the window callbacks (black-box
        // observation on macOS 26.7.3).
        BOOL hidden = [view isHiddenOrHasHiddenAncestor];
        if (hidden != wasHidden)
            sendHiddenStateChange(view, hidden);
        [view _setWindow: _window];
    }

    if (index == NSNotFound)
        [_subviews addObject: view];
    else
        [_subviews insertObject: view atIndex: index];
    [view release];

    invalidateTransform(view);

    [self setNeedsDisplayInRect: [view frame]];

    [self didAddSubview: view];

    [view viewDidMoveToSuperview];

    // A view added to a layer-backed view is layer-backed as well: it gets a
    // backing layer, as do its subviews, but does not itself want one, so it
    // loses it again when the view above stops being layer-backed, or when it
    // is moved into a view that is not layer-backed. This holds
    // whether the view above wants its layer or got it from its own superview
    // (black-box observation on macOS 10.14.4 and 26.7.3). the backing layer of a
    // -wantsUpdateLayer view counts too, so a late subview joins its group.
    // Tests: tests/appkit-layer-backed-subviews.m, tests/appkit/BackingComposition.m (checkGroup)
    if (_layer != nil && [view layer] == nil &&
        (NS_EXTRA(NSView, self)->_wantsLayer || [_superview layer] != nil || drawsThroughUpdatedLayer(self)))
        [view _createLayersInTreeIfNeeded];
    else if (_layer == nil && ![view wantsLayer] && [[view layer] isKindOfClass: [NSViewBackingLayer class]])
        [view _removeLayerBackedViewsFromTree];

    // A layer added to the superlayer goes to the end, and the layer of a view
    // that was only moved within its superview does not move at all.
    [self _synchronizeSublayerOrder];
}

- (void) addSubview: (NSView *) view {
    if (view == nil) // yes, this is silently ignored
        return;

    [self _insertSubview: view atIndex: NSNotFound];
}

- (void) addSubview: (NSView *) view
         positioned: (NSWindowOrderingMode) ordering
         relativeTo: (NSView *) relativeTo
{
    NSUInteger index = [_subviews indexOfObjectIdenticalTo: relativeTo];

    if (index == NSNotFound)
        index = (ordering == NSWindowBelow) ? 0 : NSNotFound;
    else
        index = (ordering == NSWindowBelow)
                        ? index
                        : ((index + 1 == [_subviews count]) ? NSNotFound
                                                            : index + 1);

    [self _insertSubview: view atIndex: index];
}

- (void) replaceSubview: (NSView *) oldView with: (NSView *) newView {
    if (oldView == newView)
        return;

    NSUInteger index = [_subviews indexOfObjectIdenticalTo: oldView];

    // The new view is added at the position of the old one before the old
    // one is removed (this is the order of the hooks on macOS).
    [oldView retain];
    [self _insertSubview: newView atIndex: index];
    [oldView removeFromSuperview];
    [oldView release];
}

- (void) setSubviews: (NSArray *) array {
    // This method marks as needing display per doc.s

    NSArray *wanted = [[array copy] autorelease];

    // Views that are not in the new list are removed, the new ones are added
    // with the usual hooks.
    for (NSView *view in [[_subviews copy] autorelease]) {
        if ([wanted indexOfObjectIdenticalTo: view] == NSNotFound)
            [view removeFromSuperview];
    }

    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity: [wanted count]];
    for (NSView *view in wanted) {
        if ([view superview] != self)
            [self addSubview: view];
        if ([ordered indexOfObjectIdenticalTo: view] == NSNotFound)
            [ordered addObject: view];
        [view setNeedsDisplay: YES];
    }

    // Subviews that stay are only put in the order of the list, without
    // hooks (macOS runs none for a reorder done through this method).
    if (![_subviews isEqualToArray: ordered]) {
        [_subviews setArray: ordered];
        [self _synchronizeSublayerOrder];
    }
}

- (void) sortSubviewsUsingFunction:
                 (NSComparisonResult (NS_NOESCAPE *)(__kindof NSView *, __kindof NSView *, void *)) compareFunction
                           context: (void *) context
{
    if (compareFunction == NULL || [_subviews count] < 2)
        return;

    [_subviews sortUsingFunction: compareFunction context: context];
    [self _synchronizeSublayerOrder];
    [self setNeedsDisplay: YES];
}

- (void) didAddSubview: (NSView *) subview {
    // Override hook; the default implementation does nothing.
}

- (void) willRemoveSubview: (NSView *) subview {
    // Override hook; the default implementation does nothing.
}

- (void) setAutoresizesSubviews: (BOOL) flag {
    NS_EXTRA(NSView, self)->_autoresizesSubviews = flag;
}

- (void) setAutoresizingMask: (NSAutoresizingMaskOptions) mask {
    if (NS_EXTRA(NSView, self)->_autoresizingMask == mask)
        return;
    NS_EXTRA(NSView, self)->_autoresizingMask = mask;
    layoutInputsChanged(self);
}

- (void) setFocusRingType: (NSFocusRingType) value {
    NS_EXTRA(NSView, self)->_focusRingType = value;
    [self setNeedsDisplay: YES];
}

- (void) setTag: (NSInteger) tag {
    NS_EXTRA(NSView, self)->_tag = tag;
}

- (void) _setPreviousKeyView: (NSView *) previous {
    NS_EXTRA(NSView, self)->_previousKeyView = previous;
}

// Key view links are not retained, so every view remembers which views name it as their
// next key view (several may); a deallocated view splices them through to its own next key view.
static void addKeyViewReferrer(NSView *view, NSView *referrer) {
    if (NS_EXTRA(NSView, view)->_keyViewReferrers == NULL)
        NS_EXTRA(NSView, view)->_keyViewReferrers = CFSetCreateMutable(NULL, 0, NULL);
    CFSetAddValue(NS_EXTRA(NSView, view)->_keyViewReferrers, referrer);
}

static void removeKeyViewReferrer(NSView *view, NSView *referrer) {
    if (NS_EXTRA(NSView, view)->_keyViewReferrers != NULL)
        CFSetRemoveValue(NS_EXTRA(NSView, view)->_keyViewReferrers, referrer);
}

- (void) setNextKeyView: (NSView *) next {
    NSView *old = NS_EXTRA(NSView, self)->_nextKeyView;

    if (old != nil && old != next) {
        removeKeyViewReferrer(old, self);
        if (NS_EXTRA(NSView, old)->_previousKeyView == self)
            [old _setPreviousKeyView: nil];
    }

    NS_EXTRA(NSView, self)->_nextKeyView = next;

    if (next != nil) {
        addKeyViewReferrer(next, self);
        [next _setPreviousKeyView: self];
    }
}

static void removeFromKeyViewLoop(NSView *self) {
    NSView *next = NS_EXTRA(NSView, self)->_nextKeyView;
    CFMutableSetRef referrers = NS_EXTRA(NSView, self)->_keyViewReferrers;

    if (next != nil)
        [self setNextKeyView: nil];

    if (referrers != NULL) {
        CFIndex count = CFSetGetCount(referrers);
        NSView **views = malloc(count * sizeof(NSView *));
        CFSetGetValues(referrers, (const void **) views);
        for (CFIndex i = 0; i < count; i++) {
            NS_EXTRA(NSView, views[i])->_nextKeyView = nil;
            [views[i] setNextKeyView: next == views[i] ? nil : next];
        }
        free(views);
        CFRelease(referrers);
        NS_EXTRA(NSView, self)->_keyViewReferrers = NULL;
    }
}

- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    // Documented default: a click that activates the window isn't passed on.
    return NO;
}

// There are no touch devices on this platform, so no touches are ever
// delivered; the flags are stored as the documented (deprecated) properties.
- (BOOL) acceptsTouchEvents {
    return NS_EXTRA(NSView, self)->_acceptsTouchEvents;
}

- (void) setAcceptsTouchEvents: (BOOL) accepts {
    NS_EXTRA(NSView, self)->_acceptsTouchEvents = accepts;
}

- (BOOL) wantsRestingTouches {
    return NS_EXTRA(NSView, self)->_wantsRestingTouches;
}

- (void) setWantsRestingTouches: (BOOL) wants {
    NS_EXTRA(NSView, self)->_wantsRestingTouches = wants;
}

static NSToolTipTag addToolTipArea(NSView *self, NSRect rect, id object, void *userData,
                                   NSTrackingAreaOptions options)
{
    NSTrackingArea *area = nil;

    area = [[NSTrackingArea alloc] _initWithRect: rect
                                         options: options
                                           owner: object
                                        userData: userData
                                  retainUserData: NO
                                       isToolTip: YES
                                        isLegacy: NO];
    [area _setFromTagAPI: YES];
    NSToolTipTag tag = [area _tag];
    [NS_EXTRA(NSView, self)->_trackingAreas addObject: area];
    [area release];

    [self _trackingAreasChanged];

    return tag;
}

// The view's tooltip follows its visible rect, so a view that is laid out after
// its tooltip was set (and so had empty bounds then) still shows it.
- (void) setToolTip: (NSString *) string {
    [self removeAllToolTips];
    if (string != nil && ![string isEqualToString: @""])
        addToolTipArea(self, NSZeroRect, string, NULL, NSTrackingInVisibleRect);
}

- (NSToolTipTag) addToolTipRect: (NSRect) rect
                          owner: object
                       userData: (void *) userData
{
    return addToolTipArea(self, rect, object, userData, 0);
}

// The tooltip window refers to the area it shows without retaining it, so a
// tooltip that is shown or about to be shown is taken down with its area.
static void cancelToolTipForRemovedArea(NSTrackingArea *area) {
    if (![area _isToolTip])
        return;

    NSToolTipWindow *tip = [NSToolTipWindow _sharedToolTipWindowIfCreated];
    if (tip == nil || [tip _trackingArea] != area)
        return;

    [NSObject cancelPreviousPerformRequestsWithTarget: tip selector: @selector(orderFront:) object: nil];
    [tip _setTrackingArea: nil];
    [tip orderOut: nil];
}

// A tooltip belongs to its view's place in a window, so it goes away when the
// view leaves the window or is deallocated (inference: AppKit documents no
// tooltip outliving its view).
static void cancelToolTipsOfView(NSView *view) {
    for (NSTrackingArea *area in NS_EXTRA(NSView, view)->_trackingAreas)
        cancelToolTipForRemovedArea(area);
}

// A tag that does not name an area of this view (it was removed, or was never
// issued) is ignored.
- (void) _removeAreaWithTag: (NSInteger) tag {
    NSMutableArray *areas = NS_EXTRA(NSView, self)->_trackingAreas;
    NSInteger count = [areas count];

    while (--count >= 0) {
        NSTrackingArea *area = [areas objectAtIndex: count];

        if ([area _isFromTagAPI] && [area _tag] == tag) {
            cancelToolTipForRemovedArea(area);
            [areas removeObjectAtIndex: count];
            [self _trackingAreasChanged];
            break;
        }
    }
}

- (void) removeToolTip: (NSToolTipTag) tag {
    [self _removeAreaWithTag: tag];
}

- (void) removeAllToolTips {
    NSInteger count = [NS_EXTRA(NSView, self)->_trackingAreas count];

    while (--count >= 0) {
        NSTrackingArea *area = [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: count];

        if ([area _isToolTip]) {
            cancelToolTipForRemovedArea(area);
            [NS_EXTRA(NSView, self)->_trackingAreas removeObjectAtIndex: count];
        }
    }

    [self _trackingAreasChanged];
}

- (void) addCursorRect: (NSRect) rect cursor: (NSCursor *) cursor {
    NSCursorRect *cursorRect = [[NSCursorRect alloc] initWithCursor: cursor];
    NSTrackingArea *area = nil;

    area = [[NSTrackingArea alloc]
             _initWithRect: rect
                   options: NSTrackingCursorUpdate | NSTrackingActiveInKeyWindow
                     owner: cursorRect
                  userData: NULL
            retainUserData: NO
                 isToolTip: NO
                  isLegacy: YES];
    [NS_EXTRA(NSView, self)->_trackingAreas addObject: area];
    [area release];
    [cursorRect release];

    [self _trackingAreasChanged];
}

- (void) removeCursorRect: (NSRect) rect cursor: (NSCursor *) cursor {
    NSInteger count = [NS_EXTRA(NSView, self)->_trackingAreas count];

    while (--count >= 0) {
        NSTrackingArea *area = [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: count];
        NSObject *candidate = [area owner];

        if ([area _isLegacy] == YES &&
            [candidate isKindOfClass: [NSCursorRect class]] == YES &&
            [(NSCursorRect *) candidate cursor] == cursor) {
            [NS_EXTRA(NSView, self)->_trackingAreas removeObjectAtIndex: count];
            break;
        }
    }

    [self _trackingAreasChanged];
}

- (void) discardCursorRects {
    NSInteger count = [NS_EXTRA(NSView, self)->_trackingAreas count];

    while (--count >= 0) {
        NSTrackingArea *area = [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: count];

        if ([area _isLegacy] == YES &&
            ([area options] & NSTrackingCursorUpdate)) {
            [NS_EXTRA(NSView, self)->_trackingAreas removeObjectAtIndex: count];
        }
    }

    [[self subviews] makeObjectsPerformSelector: _cmd];

    [self _trackingAreasChanged];
}

- (void) resetCursorRects {
    // do nothing
}

- (void) _collectTrackingAreasForWindowInto: (NSMutableArray *) collector {
    if (NS_EXTRA(NSView, self)->_isHidden == NO) {
        NSUInteger i, count;

        if (!NS_EXTRA(NSView, self)->_validTrackingAreas) {
            /* We don't clear the tracking areas, they are managed by the view
             * with add/remove
             */
            [self updateTrackingAreas];
            NS_EXTRA(NSView, self)->_validTrackingAreas = YES;
            // Apple's reference posts this whenever a view's tracking areas
            // were recalculated.
            [[NSNotificationCenter defaultCenter]
                    postNotificationName: NSViewDidUpdateTrackingAreasNotification
                                  object: self];
        }

        count = [NS_EXTRA(NSView, self)->_trackingAreas count];
        for (i = 0; i < count; i++) {
            NSTrackingArea *area = [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: i];
            NSRect rectOfInterest;

            // With this option the area covers whatever part of the view is
            // visible now, and the rect it was created with plays no part.
            if ([area options] & NSTrackingInVisibleRect)
                rectOfInterest = [self visibleRect];
            else
                rectOfInterest = NSIntersectionRect([area rect], [self bounds]);

            if (rectOfInterest.size.width > 0. &&
                rectOfInterest.size.height > 0.) {
                [area _setView: self];

                [area _setRectInWindow: [self convertRect: rectOfInterest
                                                   toView: nil]];

                [collector addObject: [NS_EXTRA(NSView, self)->_trackingAreas objectAtIndex: i]];
            }
        }

        NSArray *subviews = [self subviews];
        // Collect subviews' areas _after_ collecting our own.
        count = [subviews count];
        for (i = 0; i < count; i++)
            [(NSView *) [subviews objectAtIndex: i]
                    _collectTrackingAreasForWindowInto: collector];
    }
}

// A snapshot: -updateTrackingAreas overrides commonly walk the array while
// removing each area from the view.
- (NSArray *) trackingAreas {
    return [[NS_EXTRA(NSView, self)->_trackingAreas copy] autorelease];
}

- (void) _trackingAreasChanged {
    [[self window] _invalidateTrackingAreas];
}

- (void) addTrackingArea: (NSTrackingArea *) trackingArea {
    [NS_EXTRA(NSView, self)->_trackingAreas addObject: trackingArea];
    [self _trackingAreasChanged];
}

- (void) removeTrackingArea: (NSTrackingArea *) trackingArea {
    if ([NS_EXTRA(NSView, self)->_trackingAreas indexOfObjectIdenticalTo: trackingArea] == NSNotFound)
        return;

    cancelToolTipForRemovedArea(trackingArea);
    [NS_EXTRA(NSView, self)->_trackingAreas removeObjectIdenticalTo: trackingArea];
    [self _trackingAreasChanged];
}

- (void) updateTrackingAreas {
    [self _trackingAreasChanged];
}

- (NSTrackingRectTag) addTrackingRect: (NSRect) rect
                                owner: owner
                             userData: (void *) userData
                         assumeInside: (BOOL) assumeInside
{
    NSTrackingAreaOptions options =
            NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways;
    NSTrackingArea *area = nil;

    if (assumeInside == YES)
        options |= NSTrackingAssumeInside;

    area = [[NSTrackingArea alloc] _initWithRect: rect
                                         options: options
                                           owner: owner
                                        userData: NULL
                                  retainUserData: NO
                                       isToolTip: NO
                                        isLegacy: NO];
    [area _setFromTagAPI: YES];
    NSTrackingRectTag tag = [area _tag];
    [NS_EXTRA(NSView, self)->_trackingAreas addObject: area];
    [area release];

    [self _trackingAreasChanged];

    return tag;
}

- (void) removeTrackingRect: (NSTrackingRectTag) tag {
    [self _removeAreaWithTag: tag];
}

static char inputContextKey;

// Created on first use for a view that is a text input client.
// A view adopting the legacy NSTextInput protocol gets one too. Evidence: macOS (Pomlet
// tests/appkit/TextInputClient.m, efa7185c2).
- (NSTextInputContext *) inputContext {
    if (![self conformsToProtocol: @protocol(NSTextInputClient)] &&
        ![self conformsToProtocol: @protocol(NSTextInput)])
        return nil;

    NSTextInputContext *context =
            objc_getAssociatedObject(self, &inputContextKey);
    if (context == nil) {
        context = [[NSTextInputContext alloc]
                initWithClient: (id<NSTextInputClient>) self];
        objc_setAssociatedObject(self, &inputContextKey, context,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [context release];
    }
    return context;
}

// See the QUIRK at paintBackgroundColor().
- (NSColor *) backgroundColor {
    return objc_getAssociatedObject(self, &backgroundColorKey);
}

- (void) setBackgroundColor: (NSColor *) color {
    objc_setAssociatedObject(self, &backgroundColorKey, color, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [self setNeedsDisplay: YES];
}

- (void) registerForDraggedTypes: (NSArray *) types {
    types = [types copy];
    [NS_EXTRA(NSView, self)->_draggedTypes release];
    NS_EXTRA(NSView, self)->_draggedTypes = types;
}

- (void) unregisterDraggedTypes {
    [NS_EXTRA(NSView, self)->_draggedTypes release];
    NS_EXTRA(NSView, self)->_draggedTypes = nil;
}

- (NSArray *) registeredDraggedTypes {
    return NS_EXTRA(NSView, self)->_draggedTypes;
}

- (void) _deepResignFirstResponder {
    if ([_window firstResponder] == self)
        [_window makeFirstResponder: nil];

    [[self subviews] makeObjectsPerformSelector: _cmd];
}

- (void) removeFromSuperview {
    [[self retain] autorelease];
    [_superview setNeedsDisplayInRect: [self convertRect: renderedPaintBounds(self) toView: _superview]];
    [self removeFromSuperviewWithoutNeedingDisplay];
}

- (void) _removeViewWithoutDisplay: (NSView *) view {
    [_subviews removeObjectIdenticalTo: view];
}

- (void) removeFromSuperviewWithoutNeedingDisplay {
    [self _removeFromSuperviewSendingMoveHooks: YES];
}

// With hooks the superview change is announced to the view itself, as
// -viewWillMoveToSuperview: nil and -viewDidMoveToSuperview. Adding the view
// to another superview announces its own move and passes NO.
- (void) _removeFromSuperviewSendingMoveHooks: (BOOL) moveHooks {
    [[self retain] autorelease];
    NSView *removeFrom = [_superview retain];
    moveHooks = moveHooks && removeFrom != nil;
    NSWindow *window = [[self window] retain];

    if (moveHooks)
        [self viewWillMoveToSuperview: nil];
    [removeFrom willRemoveSubview: self];

    for (NSView *ancestor = _superview; ancestor != nil; ancestor = [ancestor superview]) {
        for (NSLayoutConstraint *constraint in [ancestor constraints]) {
            NSView *first = [constraint firstItem], *second = [constraint secondItem];
            if (([first isKindOfClass:[NSView class]] && [first isDescendantOf:self]) ||
                ([second isKindOfClass:[NSView class]] && [second isDescendantOf:self]))
                [constraint setActive:NO];
        }
    }

    [self _deepResignFirstResponder];
    BOOL wasHidden = [self isHiddenOrHasHiddenAncestor];
    [self _setSuperview: nil];
    // When the view only moves to another superview, the move itself tells
    // it whether its hidden state changed.
    if (moveHooks && wasHidden && !NS_EXTRA(NSView, self)->_isHidden)
        sendHiddenStateChange(self, NO);
    [self _setWindow: nil];

    [removeFrom _removeViewWithoutDisplay: self];
    if (moveHooks)
        [self viewDidMoveToSuperview];
    [window _invalidateTrackingAreas];
    [window release];
    [removeFrom release];
}

- (void) viewWillMoveToSuperview: (NSView *) view {
    // Intentionally empty.
}

- (void) viewDidMoveToSuperview {
    // Intentionally empty.
}

- (void) viewDidChangeBackingProperties {
}

// Tells this view and, depth first, its subviews that the window's backing
// properties changed.
- (void) _backingPropertiesDidChange {
    if (_layer != nil && !NS_EXTRA(NSView, self)->_layerIsHosted &&
        [_layer contentsScale] != layerBackingScale(self)) {
        configureLayerGeometry(self);
        [self setNeedsDisplay: YES];
    }
    [self viewDidChangeBackingProperties];
    for (NSView *subview in [[[self subviews] copy] autorelease])
        [subview _backingPropertiesDidChange];
}

- (void) viewDidChangeEffectiveAppearance {
}

- (NSViewController *) _viewController {
    return NS_EXTRA(NSView, self)->_viewController;
}

- (void) _setViewController: (NSViewController *) controller {
    NSViewController *previous = NS_EXTRA(NSView, self)->_viewController;

    NS_EXTRA(NSView, self)->_viewController = controller;
    if (controller != nil || [self nextResponder] == previous)
        linkResponders(self);
}

- (void) viewWillMoveToWindow: (NSWindow *) window {
    // Intentionally empty.
}

- (void) viewDidMoveToWindow {
    // Default implementation does nothing
}

- (BOOL) shouldDelayWindowOrderingForEvent: (NSEvent *) event {
    // Subclasses return YES to keep a click from bringing the window forward.
    return NO;
}

- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    int i, count = [_subviews count];

    for (i = 0; i < count; i++)
        [[_subviews objectAtIndex: i] resizeWithOldSuperviewSize: oldSize];
}

- (void) resizeWithOldSuperviewSize: (NSSize) oldSize {
    NSRect superFrame = [_superview frame];
    NSRect frame = [self frame];
    BOOL originChanged = NO, sizeChanged = NO;

    if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMinXMargin) {
        if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewWidthSizable) {
            if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxXMargin) {
                frame.origin.x += ((superFrame.size.width - oldSize.width) / 3);
                frame.size.width +=
                        ((superFrame.size.width - oldSize.width) / 3);
            } else {
                frame.origin.x += ((superFrame.size.width - oldSize.width) / 2);
                frame.size.width +=
                        ((superFrame.size.width - oldSize.width) / 2);
            }
            originChanged = YES;
            sizeChanged = YES;
        } else if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxXMargin) {
            frame.origin.x += ((superFrame.size.width - oldSize.width) / 2);
            originChanged = YES;
        } else {
            frame.origin.x += superFrame.size.width - oldSize.width;
            originChanged = YES;
        }
    } else if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewWidthSizable) {
        if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxXMargin)
            frame.size.width += ((superFrame.size.width - oldSize.width) / 2);
        else
            frame.size.width += superFrame.size.width - oldSize.width;
        sizeChanged = YES;
    } else if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxXMargin) {
        // don't move or resize
    }

    if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMinYMargin) {
        if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewHeightSizable) {
            if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxYMargin) {
                frame.origin.y +=
                        ((superFrame.size.height - oldSize.height) / 3);
                frame.size.height +=
                        ((superFrame.size.height - oldSize.height) / 3);
            } else {
                frame.origin.y +=
                        ((superFrame.size.height - oldSize.height) / 2);
                frame.size.height +=
                        ((superFrame.size.height - oldSize.height) / 2);
            }
            originChanged = YES;
            sizeChanged = YES;
        } else if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxYMargin) {
            frame.origin.y += ((superFrame.size.height - oldSize.height) / 2);
            originChanged = YES;
        } else {
            frame.origin.y += superFrame.size.height - oldSize.height;
            originChanged = YES;
        }
    } else if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewHeightSizable) {
        if (NS_EXTRA(NSView, self)->_autoresizingMask & NSViewMaxYMargin)
            frame.size.height +=
                    ((superFrame.size.height - oldSize.height) / 2);
        else
            frame.size.height += superFrame.size.height - oldSize.height;
        sizeChanged = YES;
    }

    if (originChanged || sizeChanged)
        [self setFrame: frame];
}

- (BOOL) inLiveResize {
    return NS_EXTRA(NSView, self)->_inLiveResize;
}

- (BOOL) preservesContentDuringLiveResize {
    return NO;
}

- (NSRect) rectPreservedDuringLiveResize {
    // Nothing is preserved unless a subclass opts in.
    return NSZeroRect;
}

- (void) viewWillStartLiveResize {
    NS_EXTRA(NSView, self)->_inLiveResize = YES;
    [_subviews makeObjectsPerformSelector: _cmd];
}

- (void) viewDidEndLiveResize {
    NS_EXTRA(NSView, self)->_inLiveResize = NO;
    [_subviews makeObjectsPerformSelector: _cmd];
}

- (BOOL) enterFullScreenMode: (NSScreen *) screen
                 withOptions: (NSDictionary *) options
{
    NSUnimplementedMethod();
    return NO;
}

- (BOOL) isInFullScreenMode {
    // dont issue warning
    return NO;
}

- (void) exitFullScreenModeWithOptions: (NSDictionary *) options {
    NSUnimplementedMethod();
}

- (NSClipView *) _enclosingClipView {
    id result = [self superview];

    for (; result != nil; result = [result superview])
        if ([result isKindOfClass: [NSClipView class]])
            return result;

    return nil;
}

- (void) scrollPoint: (NSPoint) point {
    NSClipView *clipView = [self _enclosingClipView];

    if (clipView != nil) {
        NSPoint origin = [self convertPoint: point toView: clipView];

        [clipView scrollToPoint: origin];
    }
}

- (BOOL) scrollRectToVisible: (NSRect) rect {
    NSClipView *clipView = [self _enclosingClipView];
    NSView *documentView = [clipView documentView];
    // Current the document view visible rect in document view space
    NSRect vRect = [clipView documentVisibleRect];
    // Convert what we want in the document view space
    rect = [documentView convertRect: rect fromView: self];

    // Do the minimal amount of scrolling to show the rect

    // Missing amount on the four directions
    CGFloat missingLeft = NSMinX(vRect) - NSMinX(rect);
    CGFloat missingRight = NSMaxX(rect) - NSMaxX(vRect);

    CGFloat missingTop = NSMinY(vRect) - NSMinY(rect);
    CGFloat missingBottom = NSMaxY(rect) - NSMaxY(vRect);

    CGFloat dx = 0.;
    CGFloat dy = 0.;

    if (missingLeft * missingRight < 0) {
        // We need to scroll in one direction - no need to scroll if we're
        // missing bits both ways or if everything is visible

        // Let's do the minimal amount of scrolling
        if (fabs(missingLeft) < fabs(missingRight)) {
            dx = -missingLeft;
        } else {
            dx = missingRight;
        }
    }

    if (missingTop * missingBottom < 0) {
        // We need to scroll in one direction - no need to scroll if we're
        // missing bits both ways or if everything is visible

        // Let's do the minimal amount of scrolling
        if (fabs(missingTop) < fabs(missingBottom)) {
            dy = -missingTop;
        } else {
            dy = missingBottom;
        }
    }
    if (dx != 0 || dy != 0) {
        NSPoint pt = vRect.origin;
        pt.x += dx;
        pt.y += dy;
        pt = [documentView convertPoint: pt toView: clipView];
        [clipView scrollToPoint: pt];
        return YES;
    }
    return NO;
}

- (void) scrollClipView: (NSClipView *) clipView toPoint: (NSPoint) newOrigin {
    [clipView scrollToPoint: newOrigin];
}

- (BOOL) mouse: (NSPoint) point inRect: (NSRect) rect {
    return NSMouseInRect(point, rect, [self isFlipped]);
}

// Only views that show the scroll position, such as NSScrollView, have anything to update.
- (void) reflectScrolledClipView: (NSClipView *) view {
}

- (void) allocateGState {
    // unimplemented
}

- (void) releaseGState {
    // unimplemented
}

- (void) setUpGState {
    // do nothing
}

- (void) renewGState {
    // do nothing
}

- (BOOL) wantsLayer {
    return NS_EXTRA(NSView, self)->_wantsLayer;
}

- (CALayer *) layer {
    return _layer;
}

- (BOOL) wantsUpdateLayer {
    return NO;
}

- (void) updateLayer {
}

- (void) prepareForReuse {
    [self setAlphaValue: 1.0];
    [self setHidden: NO];
}

- (NSEdgeInsets) alignmentRectInsets {
    return NSEdgeInsetsMake(0, 0, 0, 0);
}

// The insets are measured in the view's own coordinates, so which of top and
// bottom touches the frame's origin depends on whether the view is flipped.
- (CGFloat) firstBaselineOffsetFromTop {
    return 0;
}

- (CGFloat) lastBaselineOffsetFromBottom {
    return 0;
}

// The legacy offset stays 0 when a subclass overrides only the last baseline. Evidence: macOS
// (Pomlet tests/appkit/BaselineAnchors.m, 72ec108ad).
- (CGFloat) baselineOffsetFromBottom {
    return 0;
}

// The fitting size includes the constraints a pending update installs, so a
// stack view that was never laid out measures its views. Evidence: macOS (Pomlet
// tests/appkit/StackVerticalEqualSpacing.m measures 40 by 50 before any layout pass).
// Test: tests/appkit-view-fitting-size-updates-constraints.m
- (NSSize) fittingSize {
    [self _updateConstraintsInSubtree];
    return DarlingLayoutFittingSize(self);
}

// The frame is in the superview's coordinates, so the superview's flippedness decides which
// inset lies at the origin; a view without one uses the bottom inset. Evidence: macOS (Pomlet
// tests/appkit/AlignmentGeometryAPIs.m, 4f7c0157a).
- (NSRect) frameForAlignmentRect: (NSRect) alignmentRect {
    NSEdgeInsets insets = [self alignmentRectInsets];
    CGFloat originInset = [_superview isFlipped] ? insets.top : insets.bottom;
    return NSMakeRect(alignmentRect.origin.x - insets.left, alignmentRect.origin.y - originInset,
                      alignmentRect.size.width + insets.left + insets.right,
                      alignmentRect.size.height + insets.top + insets.bottom);
}

// QUIRK: insets larger than the frame leave an empty alignment rect at the
// middle of where the inset rect would be. Evidence: macOS (Pomlet tests/appkit/AlignmentGeometryAPIs.m).
// Test: tests/appkit-view-alignment-rect-empty.m
- (NSRect) alignmentRectForFrame: (NSRect) frame {
    NSEdgeInsets insets = [self alignmentRectInsets];
    CGFloat originInset = [_superview isFlipped] ? insets.top : insets.bottom;
    NSRect alignment = NSMakeRect(frame.origin.x + insets.left, frame.origin.y + originInset,
                                  frame.size.width - insets.left - insets.right,
                                  frame.size.height - insets.top - insets.bottom);

    if (alignment.size.width < 0) {
        alignment.origin.x += alignment.size.width / 2;
        alignment.size.width = 0;
    }
    if (alignment.size.height < 0) {
        alignment.origin.y += alignment.size.height / 2;
        alignment.size.height = 0;
    }
    return alignment;
}

- (BOOL) canDrawSubviewsIntoLayer {
    return NS_EXTRA(NSView, self)->_canDrawSubviewsIntoLayer;
}

- (void) setCanDrawSubviewsIntoLayer: (BOOL) value {
    NS_EXTRA(NSView, self)->_canDrawSubviewsIntoLayer = value;
}

- (NSTouchTypeMask) allowedTouchTypes {
    return NS_EXTRA(NSView, self)->_allowedTouchTypes;
}

- (void) setAllowedTouchTypes: (NSTouchTypeMask) value {
    NS_EXTRA(NSView, self)->_allowedTouchTypes = value;
}

- (CALayer *) makeBackingLayer {
    return [NSViewBackingLayer layer];
}

- (void) _removeLayerFromSuperlayer {
    [_layer removeFromSuperlayer];
    retireLayerContext(self);
}

// Native root-layer windows must follow the view tree as well as CALayer.
// The native windows of root layers are placed from the top of the platform window, so they must follow a
// window resize even when no view frame changed.
- (void) _updateLayerContextFrames {
    updateLayerContextFrames(self);
}

- (void) _updateLayerVisibility {
    BOOL hidden = [self isHiddenOrHasHiddenAncestor];
    [_layer setHidden: hidden];
    [NS_EXTRA(NSView, self)->_layerContext setHidden: hidden];
    for (NSView *child in _subviews)
        [child _updateLayerVisibility];
}

// Gives the root layer of a tree the context that draws the tree, or points the context it has at
// a replaced root layer. A context of the wrong kind for the tree (see layerTreeIsSoftware()) is
// replaced.
- (void) _createLayerContextIfNeeded {
    if (_layer == nil || [_superview layer] != nil || _window == nil)
        return;

    BOOL software = layerTreeIsSoftware(self);
    CALayerContext *context = NS_EXTRA(NSView, self)->_layerContext;
    if (context != nil && [context isSoftware] != software) {
        retireLayerContext(self);
        context = nil;
    }

    if (context != nil) {
        if ([context layer] != _layer)
            [context setLayer: _layer];
        return;
    }

    if (software)
        context = [[CALayerContext alloc] initWithDisplayTarget: self];
    else
        context = [[CALayerContext alloc] initWithFrame: layerContextFrame(self)];
    NS_EXTRA(NSView, self)->_layerContext = context;
    [context setLayer: _layer];
    if (!software)
        [context setSubwindow: [_window _createSubWindowWithFrame: layerContextFrame(self)]];
    [self _updateLayerVisibility];
}

- (void) _addLayerToSuperlayer {
    if (_layer == nil) {
        return;
    }
    // A rendered group's image holds its subviews, so their layers stay out of the tree
    // and are not composed a second time. Test: tests/appkit/BackingComposition.m (checkCompletedSubtree).
    if (renderedAncestor(self) != nil) {
        [self _removeLayerFromSuperlayer];
        return;
    }
    CALayer *superlayer = [_superview layer];
    if (superlayer != nil) {
        if ([_layer superlayer] != superlayer || NS_EXTRA(NSView, self)->_layerContext != nil) {
            [self _removeLayerFromSuperlayer];
            [superlayer addSublayer: _layer];
            // where the layer goes depends on the superview it now has
            configureLayerGeometry(self);
            layerTreeChanged(self);
        }
    } else {
        [self _createLayerContextIfNeeded];
        configureLayerGeometry(self);
    }
}

// The sublayers that belong to the subviews are kept in the order of the
// subviews, so that the view that is last in -subviews is drawn on top. Other
// sublayers of the view's layer (added by the application) keep their places.
- (void) _synchronizeSublayerOrder {
    if (_layer == nil)
        return;

    NSMutableArray *wanted = [NSMutableArray arrayWithCapacity: [_subviews count]];
    for (NSView *subview in _subviews) {
        CALayer *sublayer = [subview layer];
        if (sublayer != nil && [sublayer superlayer] == _layer)
            [wanted addObject: sublayer];
    }

    NSArray *current = [_layer sublayers];
    NSMutableArray *ordered = [[current mutableCopy] autorelease];
    NSUInteger next = 0;
    BOOL changed = NO;
    for (NSUInteger i = 0; i < [current count] && next < [wanted count]; i++) {
        if ([wanted indexOfObjectIdenticalTo: [current objectAtIndex: i]] == NSNotFound)
            continue;
        CALayer *sublayer = [wanted objectAtIndex: next++];
        if ([current objectAtIndex: i] != sublayer) {
            [ordered replaceObjectAtIndex: i withObject: sublayer];
            changed = YES;
        }
    }

    if (changed)
        [_layer setSublayers: ordered];
}

/*
  When turning off layering, we only turn off layers below us which did not want
  a layer Layers which did want a layer are not touched, nor are their children.
 */
- (void) _removeLayerBackedViewsFromTree {
    if (NS_EXTRA(NSView, self)->_wantsLayer) {
        [_layer removeFromSuperlayer];
        [self _createLayerContextIfNeeded];
    } else {
        [self _removeLayerFromSuperlayer];

        // A backing layer is removed regardless of whether it was set
        // implicitly or explicitly The distinction appears to be based on the
        // layers class, not how it was set (host vs. backing)
        if ([_layer isKindOfClass: [NSViewBackingLayer class]]) {
            [_layer release];
            _layer = nil;
        }

        [_subviews makeObjectsPerformSelector: _cmd];
    }
}

- (void) _createLayersInTreeIfNeeded {
    if (!NSViewLayersEnabled)
        return;

    if (_layer == nil) {
        _layer = [[self makeBackingLayer] retain];
        NS_EXTRA(NSView, self)->_layerIsHosted = NO;
        NS_EXTRA(NSView, self)->_layerContentsAreOwned = NO;
        [_layer setOpacity: NS_EXTRA(NSView, self)->_alphaValue];
        configureLayerGeometry(self);
    }

    [self _addLayerToSuperlayer];
    [self _updateLayerVisibility];

    [_subviews makeObjectsPerformSelector: _cmd];
}

- (void) setWantsLayer: (BOOL) value {
    if (!value) {
        if (NS_EXTRA(NSView, self)->_wantsLayer) {
            NS_EXTRA(NSView, self)->_wantsLayer = NO;
            [self _removeLayerBackedViewsFromTree];
        }
    } else {
        if (!NS_EXTRA(NSView, self)->_wantsLayer) {
            NS_EXTRA(NSView, self)->_wantsLayer = YES;
            [self _createLayersInTreeIfNeeded];
        }
    }
}

- (void) setLayer: (CALayer *) value {
    if (!NSViewLayersEnabled)
        return;

    if (value != _layer) {
        NS_EXTRA(NSView, self)->_layerIsHosted = value != nil;
        NS_EXTRA(NSView, self)->_layerContentsAreOwned = value != nil && !NS_EXTRA(NSView, self)->_wantsLayer;
        [_subviews makeObjectsPerformSelector: @selector
                   (_removeLayerFromSuperlayer)];

        value = [value retain];

        if (_layer == nil) {
            if (value != nil) {
                _layer = value;
                [self _addLayerToSuperlayer];
            }
        } else if (value == nil) {
            [self _removeLayerFromSuperlayer];
            [_layer release];
            _layer = nil;
        } else {
            [[_superview layer] replaceSublayer: _layer with: value];
            [_layer release];
            _layer = value;

            // The CALayerContext is created on the wantsLayer path
            // (-_addLayerToSuperlayer), so replacing the layer here left the new
            // layer without one. A CAMetalLayer with no context cannot vend
            // drawables: -[CAMetalLayer recreateDrawables] returns early without
            // _context, so -nextDrawable times out to nil and the layer never
            // renders anything. Re-point an existing context at the new layer, or
            // create one if this is the first.
            [self _createLayerContextIfNeeded];
            layerTreeChanged(self);
        }

        [_subviews
                makeObjectsPerformSelector: @selector(_addLayerToSuperlayer)];
        [self _updateLayerVisibility];
    }
}

- (NSViewLayerContentsPlacement) layerContentsPlacement {
    return NS_EXTRA(NSView, self)->_layerContentsPlacement;
}

- (void) setLayerContentsPlacement: (NSViewLayerContentsPlacement) value {
    NS_EXTRA(NSView, self)->_layerContentsPlacement = value;
}

- (NSViewLayerContentsRedrawPolicy) layerContentsRedrawPolicy {
    return NS_EXTRA(NSView, self)->_layerContentsRedrawPolicy;
}

- (void) setLayerContentsRedrawPolicy: (NSViewLayerContentsRedrawPolicy) value {
    NS_EXTRA(NSView, self)->_layerContentsRedrawPolicy = value;
}

- (NSArray *) backgroundFilters {
    NSUnimplementedMethod();
    return nil;
}

- (void) setBackgroundFilters: (NSArray *) filters {
    // FIXME: implement but dont warn
    //   NSUnimplementedMethod();
}

- (NSArray *) contentFilters {
    return NS_EXTRA(NSView, self)->_contentFilters;
}

- (void) setContentFilters: (NSArray *) filters {
    filters = [filters copy];
    [NS_EXTRA(NSView, self)->_contentFilters release];
    NS_EXTRA(NSView, self)->_contentFilters = filters;
}

- (CIFilter *) compositingFilter {
    return NS_EXTRA(NSView, self)->_compositingFilter;
}

- (void) setCompositingFilter: (CIFilter *) filter {
    filter = [filter copy];
    [NS_EXTRA(NSView, self)->_compositingFilter release];
    NS_EXTRA(NSView, self)->_compositingFilter = filter;
}

- (NSShadow *) shadow {
    return NS_EXTRA(NSView, self)->_shadow;
}

- (void) setShadow: (NSShadow *) shadow {
    shadow = [shadow copy];
    [NS_EXTRA(NSView, self)->_shadow release];
    NS_EXTRA(NSView, self)->_shadow = shadow;
}

- (BOOL) needsDisplay {
    return NS_EXTRA(NSView, self)->_needsDisplay;
}

/*
   If _needsDisplay is YES and there are no _invalidRects, invalid rect is
   bounds If _needsDisplay is YES and there are _invalidRects, invalid rect is
   union You can't just keep a running invalid rect because setting YES then
   changing the bounds should redraw the new bounds, but changing the bounds
   should not alter the invalidated rects.
 */

static NSRect unionOfInvalidRects(NSView *self) {
    NSRect result;

    if (NS_EXTRA(NSView, self)->_invalidRectCount == 0)
        result = [self visibleRect];
    else {
        int i;

        result = NS_EXTRA(NSView, self)->_invalidRects[0];

        for (i = 1; i < NS_EXTRA(NSView, self)->_invalidRectCount; i++)
            result = NSUnionRect(result, NS_EXTRA(NSView, self)->_invalidRects[i]);
    }

    return result;
}

static void removeRectFromInvalidInVisibleRect(NSView *self, NSRect rect,
                                               NSRect visibleRect)
{
    int count = NS_EXTRA(NSView, self)->_invalidRectCount;

    while (--count >= 0) {
        NS_EXTRA(NSView, self)->_invalidRects[count] =
                NSIntersectionRect(NS_EXTRA(NSView, self)->_invalidRects[count], visibleRect);

        if (NSContainsRect(rect, NS_EXTRA(NSView, self)->_invalidRects[count])) {
            int i;

            NS_EXTRA(NSView, self)->_invalidRectCount--;
            for (i = count; i < NS_EXTRA(NSView, self)->_invalidRectCount; i++)
                NS_EXTRA(NSView, self)->_invalidRects[i] = NS_EXTRA(NSView, self)->_invalidRects[i + 1];
        }
    }
    if (NS_EXTRA(NSView, self)->_invalidRectCount == 0) {
        if (NS_EXTRA(NSView, self)->_invalidRects != NULL) {
            NSZoneFree(NULL, NS_EXTRA(NSView, self)->_invalidRects);
            NS_EXTRA(NSView, self)->_invalidRects = NULL;
            // We killed the last invalidRect - we're clean now
            NS_EXTRA(NSView, self)->_needsDisplay = NO;
        } else if (NSContainsRect(rect, visibleRect)) {
            // We had no invalidRect, which means the full visibleRect was dirty
            // We're now clean
            NS_EXTRA(NSView, self)->_needsDisplay = NO;
        }
    }
}

static void clearRectsBeingRedrawn(NSView *self) {
    if (NS_EXTRA(NSView, self)->_rectsBeingRedrawn) {
        NSZoneFree(NULL, NS_EXTRA(NSView, self)->_rectsBeingRedrawn);
        NS_EXTRA(NSView, self)->_rectsBeingRedrawn = NULL;
        NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount = 0;
    }
}

static void clearInvalidRects(NSView *self) {
    if (NS_EXTRA(NSView, self)->_invalidRects != NULL)
        NSZoneFree(NULL, NS_EXTRA(NSView, self)->_invalidRects);
    NS_EXTRA(NSView, self)->_invalidRects = NULL;
    NS_EXTRA(NSView, self)->_invalidRectCount = 0;
    clearRectsBeingRedrawn(self);
}

static void clearNeedsDisplay(NSView *self) {
    if ([NSGraphicsContext inQuartzDebugMode]) {
        return;
    }
    clearInvalidRects(self);
    NS_EXTRA(NSView, self)->_needsDisplay = NO;
}

- (CADisplayLink *)displayLinkWithTarget:(id)target selector:(SEL)selector {
    _NSViewDisplayLinkTarget *proxy = [[_NSViewDisplayLinkTarget alloc]
        initWithView:self target:target selector:selector];
    CADisplayLink *link = [CADisplayLink displayLinkWithTarget:proxy selector:@selector(frame:)];
    // The link follows the refresh rate of the screen the window is on; the
    // proxy only holds the view weakly and is owned by the link.
    [link _setRefreshRateProvider:^double {
        return [proxy refreshRate];
    }];
    [proxy release];
    return link;
}

// Views marked for display while a display pass draws, while not retained. They are drawn in
// the next pass, not again in this one. Test: tests/appkit-window-invalidation-during-display.m
static CFMutableSetRef viewsInvalidatedDuringDisplay;
static int displayPassDepth;

static void noteInvalidationDuringDisplay(NSView *view) {
    if (viewsInvalidatedDuringDisplay != NULL)
        CFSetAddValue(viewsInvalidatedDuringDisplay, view);
}

- (void) setNeedsDisplay: (BOOL) flag {
    NS_EXTRA(NSView, self)->_needsDisplay = flag;
    NS_EXTRA(NSView, self)->_layerTreeOnlyNeedsComposition = NO;

    // We removed them for YES to indicate entire view, and NO for obvious
    // reasons
    clearInvalidRects(self);

    if (NS_EXTRA(NSView, self)->_needsDisplay) {
        NS_EXTRA(NSView, self)->_invalidationCount++;
        noteInvalidationDuringDisplay(self);
        // A hidden view shows nothing to redraw; it draws when it is shown, which redraws where it is (see
        // -setHidden:). An application that animates hidden views, as spinners that keep turning while hidden, would
        // otherwise have their opaque ancestors repaint their area on every frame.
        if ([self isHiddenOrHasHiddenAncestor])
            return;
        // What is behind a view that does not fill its bounds is part of what has to be redrawn, as for
        // -setNeedsDisplayInRect:. Without it an opaque ancestor that already has a smaller area
        // invalid clips the redraw to that area, and the new content is drawn over the old.
        NSView *opaqueAncestor = [self opaqueAncestor];
        if (opaqueAncestor != nil && opaqueAncestor != self)
            [opaqueAncestor setNeedsDisplayInRect: [self convertRect: renderedVisibleRect(self) toView: opaqueAncestor]];
        [[self window] setViewsNeedDisplay: YES];
        invalidateRenderedAncestor(self);
    }
}

- (void) setNeedsDisplayInRect: (NSRect) rect {
    NS_EXTRA(NSView, self)->_layerTreeOnlyNeedsComposition = NO;
    NS_EXTRA(NSView, self)->_invalidationCount++;
    noteInvalidationDuringDisplay(self);
    // As in -setNeedsDisplay:, a hidden view only remembers that it has to draw, all of it.
    if ([self isHiddenOrHasHiddenAncestor]) {
        clearInvalidRects(self);
        NS_EXTRA(NSView, self)->_needsDisplay = YES;
        return;
    }
    invalidateRenderedAncestor(self);
    // We only add rects if its not the entire view
    if (!NS_EXTRA(NSView, self)->_needsDisplay || NS_EXTRA(NSView, self)->_invalidRects != NULL) {
        NSRect visibleRect = renderedVisibleRect(self);
        rect = NSIntersectionRect(visibleRect, rect);
        if (NSContainsRect(rect, visibleRect)) {
            clearInvalidRects(self); // Everything is dirty
        } else {
            // All of our clipping done by the context is rounded - so we need
            // to do the same here else we might get some artifact on clipping
            // borders
            rect = [self convertRect: rect toView: nil];
            rect = NSIntegralRect(rect);
            rect = [self convertRect: rect fromView: nil];
            NS_EXTRA(NSView, self)->_invalidRectCount++;
            NS_EXTRA(NSView, self)->_invalidRects = NSZoneRealloc(NULL, NS_EXTRA(NSView, self)->_invalidRects,
                                          sizeof(NSRect) * NS_EXTRA(NSView, self)->_invalidRectCount);
            NS_EXTRA(NSView, self)->_invalidRects[NS_EXTRA(NSView, self)->_invalidRectCount - 1] = rect;
        }
        clearRectsBeingRedrawn(self);

        // We also needs to be sure all of our superviews will properly redraw
        // this area, even if they are smart about what to redraw (using
        // needsDisplayInRect:)
        NSView *opaqueAncestor = [self opaqueAncestor];
        if (opaqueAncestor != self) {
            NSRect dirtyRect = [self convertRect: rect toView: opaqueAncestor];
            [opaqueAncestor setNeedsDisplayInRect: dirtyRect];
        }
    }

    NS_EXTRA(NSView, self)->_needsDisplay = YES;
    [[self window] setViewsNeedDisplay: YES];
}

// The ring is drawn by the superview, around the mask, so the area to redraw is the rectangle in the superview
// widened by the reach of the ring.
- (void) setKeyboardFocusRingNeedsDisplayInRect: (NSRect) rect {
    NSView *superview = [self superview];

    if (superview == nil)
        return;
    [superview setNeedsDisplayInRect: NSInsetRect([self convertRect: rect toView: superview], -4, -4)];
}

- (NSBezierPath *) _focusRingShape {
    return nil;
}

// A change of the keyboard focus to or from this view (or its field editor): redraw its ring, which is gone from
// the mask bounds once the view has lost the focus.
- (void) _focusRingStateChanged {
    NSRect mask = [self focusRingMaskBounds];

    [self setKeyboardFocusRingNeedsDisplayInRect: NSIsEmptyRect(mask) ? [self bounds] : mask];
}

+ (NSView *) _focusRingViewForResponder: (NSResponder *) responder {
    return focusRingViewForResponder(responder);
}

// No mask by default; subclasses that draw one also report its bounds.
- (NSRect) focusRingMaskBounds {
    return NSZeroRect;
}

- (void) drawFocusRingMask {
}

- (void) translateRectsNeedingDisplayInRect: (NSRect) rect by: (NSSize) delta {
    NSUnimplementedMethod();
}

static NSView *viewBeingPrinted = nil;

// A view drawing into its own layer through the inherited focus whose layer contents are missing or no
// longer the size of the bitmap that focus would draw into.
static BOOL layerContentsNeedFullRedraw(NSView *view) {
    if (view->_layer == nil || [view wantsUpdateLayer] || viewBeingPrinted != nil)
        return NO;

    SEL focusSelectors[] = {@selector(lockFocus), @selector(_lockFocusInContext:)};
    for (unsigned i = 0; i != 2; ++i) {
        SEL selector = focusSelectors[i];
        if ([view methodForSelector: selector] != class_getMethodImplementation([NSView class], selector))
            return NO;
    }

    id contents = [view->_layer contents];
    if (contents == nil || CFGetTypeID((CFTypeRef) contents) != CGImageGetTypeID())
        return YES;

    CGSize size = layerPixelSize(view);
    CGImageRef image = (CGImageRef) contents;
    return CGImageGetWidth(image) != (size_t) size.width || CGImageGetHeight(image) != (size_t) size.height;
}

// A -wantsUpdateLayer view gives its layer its contents itself, so the view
// draws no bitmap into it (see -_lockFocusInContext: and -unlockFocus), and only a layer class with
// its own -display is asked to display: CALayer's would replace the contents with an empty bitmap.
// A layer-backed view whose class does not override -drawRect: and that has no background colour
// draws nothing into its layer, so, as on macOS, where AppKit gives such a view no backing store,
// the layer gets no bitmap that would only be cleared and composed again on every display. Test: tests/appkit/LayerDrawsNothing.m
static BOOL layerDrawsNothing(NSView *view) {
    return view->_layer != nil && viewBeingPrinted == nil && ![view wantsUpdateLayer] &&
           !NS_EXTRA(NSView, view)->_layerContentsAreOwned && !NSShowAllViews &&
           ![NSGraphicsContext inQuartzDebugMode] && !hasRenderedSubtree(view) && !overridesDrawRect(view) &&
           objc_getAssociatedObject(view, &backgroundColorKey) == nil;
}

static BOOL layerImplementsDisplay(CALayer *layer) {
    return [[layer class] instanceMethodForSelector: @selector(display)] !=
           [CALayer instanceMethodForSelector: @selector(display)];
}

// The root of the software layer tree being displayed, see -displayRectIgnoringOpacity:.
static __thread NSView *softwareDisplayRoot;

- (BOOL) canDraw {
    return (viewBeingPrinted != nil &&
            [self isDescendantOf: viewBeingPrinted]) ||
           (_window != nil && ![self isHiddenOrHasHiddenAncestor]);
}

// Cocotron always draws views serially on the main thread, so this is only a
// hint that is stored (and archived) for callers that read it back.
- (BOOL) canDrawConcurrently {
    return NS_EXTRA(NSView, self)->_canDrawConcurrently;
}

- (void) viewWillDraw {
    [_subviews makeObjectsPerformSelector: _cmd];
}

- (void) setCanDrawConcurrently: (BOOL) canDraw {
    NS_EXTRA(NSView, self)->_canDrawConcurrently = canDraw;
}

// Content a view shows above what its -updateLayer set (see NSButton).
- (void) _drawContentOverUpdatedLayer {
}

// Tags the bitmap context -lockFocus makes for a view's layer with the view
static char layerFocusKey;

// A layer's contents image made by -unlockFocus shares the pixels of the bitmap context the
// view drew into instead of copying them, and keeps that context alive; the key tags it with the context.
// The next -lockFocus draws into that context again when nothing else holds either of them, and
// otherwise copies the pixels into a new bitmap, so an image someone kept never changes.
// Test: tests/appkit/LayerFocusPixels.m
static char layerSnapshotKey;

// Set while -display redraws and clears all of a layer, so -lockFocus starts it from a clear
// bitmap instead of copying the pixels that are about to be cleared. Test: tests/appkit/LayerDisplayPixels.m
static BOOL layerFocusRedrawsAll;

static void releaseLayerPixels(void *info, void *data) {
    free(data);
}

static void releaseLayerContext(void *info, const void *data, size_t size) {
    CGContextRelease((CGContextRef) info);
}

static CGImageRef createLayerSnapshot(CGContextRef context) {
    size_t height = CGBitmapContextGetHeight(context);
    size_t bytesPerRow = CGBitmapContextGetBytesPerRow(context);
    CGDataProviderRef provider = CGDataProviderCreateWithData(
            CGContextRetain(context), CGBitmapContextGetData(context), bytesPerRow * height, releaseLayerContext);
    CGImageRef image = CGImageCreate(
            CGBitmapContextGetWidth(context), height, CGBitmapContextGetBitsPerComponent(context),
            CGBitmapContextGetBitsPerPixel(context), bytesPerRow, CGBitmapContextGetColorSpace(context),
            CGBitmapContextGetBitmapInfo(context), provider, NULL, false, kCGRenderingIntentDefault);

    CGDataProviderRelease(provider);
    if (image != NULL)
        objc_setAssociatedObject((id) image, &layerSnapshotKey, (id) context, OBJC_ASSOCIATION_ASSIGN);
    return image;
}

- (void) _lockFocusInContext: (NSGraphicsContext *) context {
    NSGraphicsContext *windowContext = [_window graphicsContext];

    if (context == nil) {
        if (viewBeingPrinted != nil) {
            context = [[NSPrintOperation currentOperation] context];
        } else if (_layer != nil && ![self wantsUpdateLayer]) {
            CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
            CGSize pixelSize = layerPixelSize(self);
            size_t pixelsWide = pixelSize.width;
            size_t pixelsHigh = pixelSize.height;
            size_t bytesPerRow = pixelsWide * 4;
            // The layer keeps what the view drew before: drawing (a redisplay
            // of a dirty rect, or a lockFocus of the view) only changes the
            // part it draws, as in a window's backing store.
            id previous = [_layer contents];
            CGImageRef image = NULL;
            if (previous != nil && CFGetTypeID((CFTypeRef) previous) == CGImageGetTypeID() &&
                CGImageGetWidth((CGImageRef) previous) == pixelsWide &&
                CGImageGetHeight((CGImageRef) previous) == pixelsHigh)
                image = (CGImageRef) previous;
            if (layerFocusRedrawsAll)
                image = NULL;
            CGContextRef snapshotContext = NULL;
            if (image != NULL && CGImageGetBytesPerRow(image) == bytesPerRow)
                snapshotContext = (CGContextRef) objc_getAssociatedObject(previous, &layerSnapshotKey);

            // Only the layer holds the image, and only the image the context.
            CGContextRef graphicsPort = NULL;
            if (snapshotContext != NULL && CFGetRetainCount(previous) == 1 &&
                CFGetRetainCount(snapshotContext) == 1)
                graphicsPort = CGContextRetain(snapshotContext);

            if (graphicsPort == NULL) {
                const void *previousPixels = snapshotContext != NULL ? [(O2Image *) image directBytes] : NULL;
                void *pixels = NULL;
                if (pixelsWide > 0 && pixelsHigh > 0)
                    pixels = previousPixels != NULL ? malloc(bytesPerRow * pixelsHigh)
                                                    : calloc(pixelsHigh, bytesPerRow);
                if (pixels != NULL && previousPixels != NULL)
                    memcpy(pixels, previousPixels, bytesPerRow * pixelsHigh);
                graphicsPort = CGBitmapContextCreateWithData(
                        pixels, pixelsWide, pixelsHigh, 8, bytesPerRow, colorSpace,
                        kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host,
                        pixels != NULL ? releaseLayerPixels : NULL, NULL);
                if (graphicsPort != NULL && image != NULL && (pixels == NULL || previousPixels == NULL))
                    CGContextDrawImage(graphicsPort, CGRectMake(0, 0, pixelsWide, pixelsHigh), image);
            }
            context = [NSGraphicsContext
                    graphicsContextWithGraphicsPort: graphicsPort
                                            flipped: NO];
            objc_setAssociatedObject(context, &layerFocusKey, self, OBJC_ASSOCIATION_ASSIGN);
            CGColorSpaceRelease(colorSpace);
            CGContextRelease(graphicsPort); // we'll re-fetch it below
        } else {
            context = windowContext;
        }
    }
    CGContextRef graphicsPort = [context graphicsPort];

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: context];

    [[context focusStack] addObject: self];

    CGContextSaveGState(graphicsPort);
    CGContextResetClip(graphicsPort);

    if (context == windowContext) {
        CGContextSetCTM(graphicsPort, [self transformToWindow]);
        CGContextClipToRect(graphicsPort, renderedVisibleRect(self));
    } else {
        CGAffineTransform transform = CGAffineTransformIdentity;
        if (viewBeingPrinted != nil) {
            transform = CGAffineTransformConcat(
                    [self transformToWindow],
                    [viewBeingPrinted transformFromWindow]);
        }
        NSView *targetView = viewBeingPrinted == nil ? self : viewBeingPrinted;
        transform = CGAffineTransformConcat(transform,
                                            [targetView transformToLayer]);
        if (objc_getAssociatedObject(context, &layerFocusKey) == self) {
            CGFloat scale = [_layer contentsScale];
            transform = CGAffineTransformConcat(transform, CGAffineTransformMakeScale(scale, scale));
        }
        CGContextSetCTM(graphicsPort, transform);
    }

    // The clip was reset, so the shapes of all enclosing views apply again.
    for (NSView *ancestor = self; ancestor != nil; ancestor = [ancestor superview])
        clipToViewShape(ancestor, self, graphicsPort);

    [self setUpGState];
}

- (void) lockFocus {
    [self _lockFocusInContext: nil];
}

- (BOOL) lockFocusIfCanDraw {
    if ([self canDraw]) {
        [self lockFocus];
        return YES;
    }
    return NO;
}

- (BOOL) lockFocusIfCanDrawInContext: (NSGraphicsContext *) context {
    if (context != nil) {
        [self _lockFocusInContext: context];
        return YES;
    }
    return NO;
}

- (void) unlockFocus {
    NSGraphicsContext *graphicsContext = [NSGraphicsContext currentContext];
    CGContextRef context = [graphicsContext graphicsPort];

    // Only drawing into the bitmap -lockFocus made for the layer becomes its contents, not
    // drawing into a context the caller passed, and AppKit doesn't draw into the layer of a layer-hosting view,
    // whose contents the app sets. Tests: tests/appkit/LayerContextOwnership.m, LayerFramePresentation.m
    BOOL layerFocus = objc_getAssociatedObject(graphicsContext, &layerFocusKey) == self;
    if (layerFocus && _layer != nil && context != NULL && !NS_EXTRA(NSView, self)->_layerContentsAreOwned) {
        CGImageRef image = createLayerSnapshot(context);
        [_layer setContents:(id)image];
        CGImageRelease(image);
    }

    CGContextRestoreGState(context);

    [[graphicsContext focusStack] removeLastObject];
    [NSGraphicsContext restoreGraphicsState];
}

- (BOOL) needsToDrawRect: (NSRect) rect {
    BOOL needsToDrawRect = NO;

    if (NSIntersectsRect(rect, NS_EXTRA(NSView, self)->_visibleRect)) {
        const NSRect *rects;
        NSInteger count;
        [self getRectsBeingDrawn: &rects count: &count];
        if (count) {
            for (int i = 0; i < count && needsToDrawRect == NO; i++) {
                needsToDrawRect = NSIntersectsRect(rect, rects[i]);
            }
        }
    }
    return needsToDrawRect;
}

- (void) getRectsBeingDrawn: (const NSRect **) rects
                      count: (NSInteger *) count
{
    // This method returns all the rects being drawn concerning the view
    // That's all of the dirty rects from the view, but also all the ones
    // from the superview that might have caused the redraw.
    // Since invalidating a rect also invalidates the first opaque superview,
    // only the opaque views need to be checked
    *rects = NS_EXTRA(NSView, self)->_rectsBeingRedrawn;
    *count = NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount;

    if (NS_EXTRA(NSView, self)->_rectsBeingRedrawn == NULL) {
        NSView *opaqueAncestor = [self opaqueAncestor];
        if (opaqueAncestor != self) {
            // Ask our opaque ancestor what to draw. opaqueAncestor is nil when
            // nothing up the chain is opaque; a message to nil fills in nothing.
            const NSRect *ancestorRects = NULL;
            NSInteger ancestorRectsCount = 0;
            [opaqueAncestor getRectsBeingDrawn: &ancestorRects
                                         count: &ancestorRectsCount];
            NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount = ancestorRects ? ancestorRectsCount : 0;
            if (NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount) {
                NS_EXTRA(NSView, self)->_rectsBeingRedrawn = NSZoneCalloc(NULL, NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount,
                                                  sizeof(NSRect));
                int rectsCount = 0;
                for (int i = 0; i < NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount; ++i) {
                    NSRect r = [opaqueAncestor convertRect: ancestorRects[i]
                                                    toView: self];
                    // No need for the rects that are outside of the visibleRect
                    if (NSIntersectsRect(r, NS_EXTRA(NSView, self)->_visibleRect)) {
                        NS_EXTRA(NSView, self)->_rectsBeingRedrawn[rectsCount++] = r;
                    }
                }
                // Later calls return the cached list, so it keeps only the rects kept here.
                NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount = rectsCount;
                *rects = NS_EXTRA(NSView, self)->_rectsBeingRedrawn;
                *count = rectsCount;
            }
        } else {
            // We're opaque - concatenate our invalid rect with the one from the
            // previous opaque view
            NSView *view = [self superview];
            if (view) {
                NSView *opaqueAncestor = [view opaqueAncestor];
                // Stay empty when no ancestor is opaque (opaqueAncestor is nil).
                const NSRect *ancestorRects = NULL;
                NSInteger ancestorRectsCount = 0;
                [opaqueAncestor getRectsBeingDrawn: &ancestorRects
                                             count: &ancestorRectsCount];
                if (ancestorRects == NULL)
                    ancestorRectsCount = 0;
                if (ancestorRectsCount || NS_EXTRA(NSView, self)->_invalidRectCount) {
                    NS_EXTRA(NSView, self)->_rectsBeingRedrawn = NSZoneCalloc(
                            NULL, NS_EXTRA(NSView, self)->_invalidRectCount + ancestorRectsCount,
                            sizeof(NSRect));
                    NSInteger rectsCount = 0;
                    for (int i = 0; i < ancestorRectsCount; ++i) {
                        NSRect r = [opaqueAncestor convertRect: ancestorRects[i]
                                                        toView: self];
                        // No need for the rects that are outside of the
                        // visibleRect
                        if (NSIntersectsRect(r, NS_EXTRA(NSView, self)->_visibleRect)) {
                            NS_EXTRA(NSView, self)->_rectsBeingRedrawn[rectsCount++] = r;
                        }
                    }
                    for (int i = 0; i < NS_EXTRA(NSView, self)->_invalidRectCount; ++i) {
                        NS_EXTRA(NSView, self)->_rectsBeingRedrawn[rectsCount++] = NS_EXTRA(NSView, self)->_invalidRects[i];
                    }
                    NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount = rectsCount;
                    *rects = NS_EXTRA(NSView, self)->_rectsBeingRedrawn;
                    *count = NS_EXTRA(NSView, self)->_rectsBeingRedrawnCount;
                }
            }
        }
    }
    // We had no info and no opaque ancestor gave us any useful rect - just use
    // our invalid rects
    if (*rects == NULL) {
        if (NS_EXTRA(NSView, self)->_invalidRects == NULL) {
            if (NS_EXTRA(NSView, self)->_needsDisplay) {
                *rects = &NS_EXTRA(NSView, self)->_visibleRect;
                *count = 1;
            }
        } else {
            *rects = NS_EXTRA(NSView, self)->_invalidRects;
            *count = NS_EXTRA(NSView, self)->_invalidRectCount;
        }
    }
}

- (void) getRectsExposedDuringLiveResize: (NSRect) rects
                                   count: (NSInteger *) count
{
    NSUnimplementedMethod();
}

- (BOOL) shouldDrawColor {
    // Documented default: views draw in colour, printing to a black and white
    // device is the only case that turns it off.
    return YES;
}

- (NSView *) opaqueAncestor {
    if ([self isOpaque])
        return self;

    return [[self superview] opaqueAncestor];
}

- (void) display {
    [self displayRect: [self visibleRect]];
}

// The display methods walk a snapshot of the subviews, since drawing may add or remove views. The
// snapshot is kept on the stack for the usual small counts instead of copying the array for every
// view displayed; the views in it are retained until the walk ends.
enum { kSubviewSnapshotInline = 16 };
typedef struct {
    NSView **views;
    NSUInteger count;
    NSView *inlineViews[kSubviewSnapshotInline];
} SubviewSnapshot;

static void takeSubviewSnapshot(NSView *self, SubviewSnapshot *snapshot) {
    NSUInteger count = [self->_subviews count];
    snapshot->count = count;
    snapshot->views = count <= kSubviewSnapshotInline ? snapshot->inlineViews : malloc(count * sizeof(NSView *));
    if (count != 0)
        [self->_subviews getObjects: snapshot->views range: NSMakeRange(0, count)];
    for (NSUInteger i = 0; i < count; ++i)
        [snapshot->views[i] retain];
}

static void releaseSubviewSnapshot(SubviewSnapshot *snapshot) {
    for (NSUInteger i = 0; i < snapshot->count; ++i)
        [snapshot->views[i] release];
    if (snapshot->views != snapshot->inlineViews)
        free(snapshot->views);
}

- (void) _displayIfNeededWithoutViewWillDraw {
    if (displayPassDepth++ == 0)
        viewsInvalidatedDuringDisplay = CFSetCreateMutable(NULL, 0, NULL);

    if ([self needsDisplay] && !CFSetContainsValue(viewsInvalidatedDuringDisplay, self)) {
        [self displayRect: unionOfInvalidRects(self)];
        clearNeedsDisplay(self);
    }

    SubviewSnapshot snapshot;
    takeSubviewSnapshot(self, &snapshot);
    for (NSUInteger index = 0; index < snapshot.count; ++index) {
        NSView *subView = snapshot.views[index];
        [subView _displayIfNeededWithoutViewWillDraw];
    }
    releaseSubviewSnapshot(&snapshot);

    if (--displayPassDepth == 0) {
        CFRelease(viewsInvalidatedDuringDisplay);
        viewsInvalidatedDuringDisplay = NULL;
    }
}

- (void) displayIfNeeded {
    [self viewWillDraw];
    [self _displayIfNeededWithoutViewWillDraw];
}

- (void) displayIfNeededInRect: (NSRect) rect {

    rect = NSIntersectionRect(unionOfInvalidRects(self), rect);

    if ([self needsDisplay])
        [self displayRect: rect];

    SubviewSnapshot snapshot;
    takeSubviewSnapshot(self, &snapshot);
    for (NSUInteger index = 0; index < snapshot.count; ++index) {
        NSView *child = snapshot.views[index];
        NSRect converted = NSIntersectionRect(
                [self convertRect: rect toView: child], [child bounds]);
        if (!NSIsEmptyRect(converted)) {
            [child displayIfNeededInRect: converted];
        }
    }
    releaseSubviewSnapshot(&snapshot);
}

- (void) displayIfNeededInRectIgnoringOpacity: (NSRect) rect {

    rect = NSIntersectionRect(unionOfInvalidRects(self), rect);

    if ([self needsDisplay])
        [self displayRectIgnoringOpacity: rect];

    SubviewSnapshot snapshot;
    takeSubviewSnapshot(self, &snapshot);
    for (NSUInteger index = 0; index < snapshot.count; ++index) {
        NSView *child = snapshot.views[index];
        NSRect converted = NSIntersectionRect(
                [self convertRect: rect toView: child], [child bounds]);

        if (!NSIsEmptyRect(converted)) {
            [child displayIfNeededInRectIgnoringOpacity: converted];
        }
    }
    releaseSubviewSnapshot(&snapshot);
}

- (void) displayIfNeededIgnoringOpacity {

    if ([self needsDisplay])
        [self displayRectIgnoringOpacity: unionOfInvalidRects(self)];

    SubviewSnapshot snapshot;
    takeSubviewSnapshot(self, &snapshot);
    for (NSUInteger index = 0; index < snapshot.count; ++index) {
        NSView *child = snapshot.views[index];
        [child displayIfNeededIgnoringOpacity];
    }
    releaseSubviewSnapshot(&snapshot);
}

// Redraws the views that lie above view (later siblings of the view and of its ancestors) where they
// overlap rect, in view's coordinates, so that what view just drew stays beneath them. On macOS a
// window of a program built against the 10.14 SDK or later is layer-backed, and its layers composite
// siblings in subview order whichever of them redraws.
static void displayViewsAbove(NSView *view, NSRect rect) {
    for (NSView *superview = [view superview]; superview != nil && !NSIsEmptyRect(rect);
         view = superview, superview = [view superview]) {
        rect = NSIntersectionRect([view convertRect: rect toView: superview], [superview bounds]);

        SubviewSnapshot snapshot;
        takeSubviewSnapshot(superview, &snapshot);
        BOOL above = NO;
        for (NSUInteger index = 0; index < snapshot.count; ++index) {
            NSView *sibling = snapshot.views[index];
            if (sibling == view) {
                above = YES;
                continue;
            }
            if (!above || [sibling isHidden])
                continue;

            NSRect overlap = NSIntersectionRect([superview convertRect: rect toView: sibling], [sibling bounds]);
            if (!NSIsEmptyRect(overlap))
                [sibling displayRectIgnoringOpacity: overlap];
        }
        releaseSubviewSnapshot(&snapshot);
    }
}

- (void) displayRect: (NSRect) rect {
    NSView *opaque = [self opaqueAncestor];

    if (opaque != self)
        rect = [self convertRect: rect toView: opaque];
    [opaque displayRectIgnoringOpacity: rect];
    if ([opaque window] != nil)
        displayViewsAbove(opaque, rect);
}

// The views whose display is in progress on this thread. Displaying one of them again from its own drawing, as
// -displayIfNeeded or -display called from -updateLayer or -drawRect: does, draws nothing: the view counts as
// clean while it draws, so that what it marks for display while drawing is drawn by the next display pass.
// Test: tests/appkit/DisplayDuringDraw.m.
static __thread CFMutableSetRef viewsBeingDisplayed;

- (void) displayRectIgnoringOpacity: (NSRect) rect {
    if (viewsBeingDisplayed == NULL)
        viewsBeingDisplayed = CFSetCreateMutable(NULL, 0, NULL);
    if (CFSetContainsValue(viewsBeingDisplayed, self))
        return;

    NSObject *previousPass = maskDisplayPass;
    NSView *previousExpected = maskDisplayExpectedReceiver;
    BOOL ownsPass = previousPass == nil || previousExpected != self;

    maskDisplayExpectedReceiver = nil;
    if (ownsPass)
        maskDisplayPass = [[NSObject alloc] init];
    CFSetAddValue(viewsBeingDisplayed, self);
    @try {
        [self _displayRectIgnoringOpacityInMaskPass: rect];
    } @finally {
        CFSetRemoveValue(viewsBeingDisplayed, self);
        if (ownsPass)
            [maskDisplayPass release];
        maskDisplayPass = previousPass;
        maskDisplayExpectedReceiver = previousExpected;
    }
}

// Displays the subviews where they lie in rect, in the view's coordinates; a rendered group draws its own.
static void displaySubviewsInRect(NSView *self, NSRect rect) {
    if (hasRenderedSubtree(self))
        return;

    SubviewSnapshot snapshot;
    takeSubviewSnapshot(self, &snapshot);
    for (NSUInteger index = 0; index < snapshot.count; ++index) {
        NSView *child = snapshot.views[index];
        NSRect check = childPaintRect(child, [self convertRect: rect toView: child]);

        if (!NSIsEmptyRect(check))
            displayScheduledChild(child, check);
    }
    releaseSubviewSnapshot(&snapshot);
}

- (void) _displayRectIgnoringOpacityInMaskPass: (NSRect) rect {
    // A view inside a rendered group is painted as part of the group's image.
    NSView *group = renderedAncestor(self);
    if (group != nil) {
        displayScheduledChild(group, renderedVisibleRect(group));
        return;
    }

    // A view drawn through -updateLayer gets its backing layer before it is displayed, as
    // when drawn into a context (see drawsThroughUpdatedLayer()). Test: tests/appkit/BackingComposition.m.
    if (_layer == nil && viewBeingPrinted == nil && drawsThroughUpdatedLayer(self))
        [self _createLayersInTreeIfNeeded];

    NSRect visibleRect = renderedVisibleRect(self);

    // A layer whose contents no longer fit the view starts from an empty bitmap (see
    // -_lockFocusInContext:), so all of it is drawn (tests/appkit/BackingDamage.m, b8ea128e3).
    BOOL fullRedraw = layerContentsNeedFullRedraw(self);
    if (fullRedraw)
        rect = NSUnionRect(rect, [self bounds]);

    // Subviews paint in all of the paint rect, the view itself in its visible rect
    NSRect paintRect = hasRenderedSubtree(self) ? visibleRect : [self _paintRect];
    NSRect region = NSIntersectionRect(rect, paintRect);

    rect = NSIntersectionRect(rect, visibleRect);

    if (NSIsEmptyRect(region))
        return;

    // The views of a software layer tree draw into their layers while the tree's
    // root is displayed, and the root then draws the tree into the window. A view in the tree that is
    // displayed on its own is displayed through the root, starting from the opaque view under it, so
    // that what lies under the tree is drawn again before the layers are blended onto it.
    NSView *softwareRoot = viewBeingPrinted == nil ? softwareLayerRoot(self) : nil;
    if (softwareRoot != nil && softwareRoot != self && softwareRoot != softwareDisplayRoot) {
        NS_EXTRA(NSView, softwareRoot)->_layerTreeOnlyNeedsComposition = NO;
        [softwareRoot displayRect: [self convertRect: region toView: softwareRoot]];
        return;
    }

    NSView *previousDisplayRoot = softwareDisplayRoot;
    if (softwareRoot == self)
        softwareDisplayRoot = self;

    NSUInteger invalidations = NS_EXTRA(NSView, self)->_invalidationCount;

    BOOL shouldFlush = NO;
    BOOL onlyCompose = softwareRoot == self && NS_EXTRA(NSView, self)->_layerTreeOnlyNeedsComposition &&
                       [_layer contents] != nil;
    NS_EXTRA(NSView, self)->_layerTreeOnlyNeedsComposition = NO;

    // Composing the tree again draws no view: what the views drew is in their layers, and a view marked for
    // display is drawn after this, as the window displays the views under this one.
    if (onlyCompose)
        ;
    else if ([self canDraw] && NSIsEmptyRect(rect))
        displaySubviewsInRect(self, region);
    else if ([self canDraw]) {
        // This view must be locked/unlocked prior to drawing subviews otherwise
        // gState changes may affect subviews.
        NS_EXTRA(NSView, self)->_displayCount++;
        NS_EXTRA(NSView, self)->_lastDisplayRect = rect;
        const NSRect *rects;
        NSInteger rectsCount;
        [self getRectsBeingDrawn: &rects count: &rectsCount];
        NSRect bounds = [self bounds];
        layerFocusRedrawsAll = viewBeingPrinted == nil && ![self wantsUpdateLayer] && NSContainsRect(rect, bounds);
        for (NSInteger i = 0; layerFocusRedrawsAll && !fullRedraw && i < rectsCount; i++)
            layerFocusRedrawsAll = i == 0 && NSContainsRect(rects[i], bounds);
        layerFocusRedrawsAll = layerFocusRedrawsAll && (fullRedraw || rectsCount > 0);
        // A view that draws nothing keeps an empty layer instead of a clear bitmap, except the root of
        // a layer tree composed into a window, whose contents erase what the tree showed there before.
        BOOL drawsNothing = softwareRoot != self && layerDrawsNothing(self) &&
                            ([_layer contents] == nil || layerFocusRedrawsAll);
        if (drawsNothing) {
            layerFocusRedrawsAll = NO;
            [_layer setContents: nil];
        } else {
            [self lockFocus];
            layerFocusRedrawsAll = NO;

            NSGraphicsContext *context = [NSGraphicsContext currentContext];
            CGContextRef graphicsPort = [context graphicsPort];

            shouldFlush = [context isDrawingToScreen];

            CGContextClipToRect(graphicsPort, rect);

            // Rect only bounds the rects being drawn; a view under an opaque view that redraws
            // several areas may lie in just one of them, or in none, and must not paint over the parts its
            // ancestor did not erase (tests/appkit/RepeatedRedrawErases.m). A full redraw draws all of rect.
            if (!fullRedraw)
                clipToRectsBeingDrawn(graphicsPort, rects, rectsCount);

            // A layer keeps its earlier contents (see -_lockFocusInContext:), so
            // the part being redrawn starts out clear, as a new layer does.
            // The view's shape does not limit the clear, so old pixels outside a changed shape
            // disappear too (tests/appkit/BackingDamage.m, b8ea128e3).
            if (_layer != nil && viewBeingPrinted == nil && ![self wantsUpdateLayer]) {
                CGContextSaveGState(graphicsPort);
                CGContextResetClip(graphicsPort);
                if (!fullRedraw)
                    clipToRectsBeingDrawn(graphicsPort, rects, rectsCount);
                CGContextClearRect(graphicsPort, rect);
                CGContextRestoreGState(graphicsPort);
            }

            // [_window dirtyRect:[self convertRect:rect toView:nil]];
            if ([NSGraphicsContext inQuartzDebugMode]) {
                [[NSColor yellowColor] set];
                NSRectFill(rect);
            } else {
                if (_layer != nil && [self wantsUpdateLayer]) {
                    updateLayerDrawing(self, rect);
                    // A custom backing layer may implement -display (e.g. a Metal
                    // blit layer). View invalidation must also invalidate that layer.
                    if (layerImplementsDisplay(_layer))
                        [_layer setNeedsDisplay];
                }
                else if (!drawRenderedSubtree(self, graphicsPort))
                    drawContent(self, rect);
                // The OpenGL drawable beneath the window shows through the view; its subviews
                // draw over it.
                if ([NSOpenGLContext _viewShowsDrawableBelowWindow: self])
                    CGContextClearRect(graphicsPort, rect);
                else if ([self isOpaque] && !(_layer != nil && [self wantsUpdateLayer]) &&
                         [NSOpenGLContext _windowShowsDrawableBelow: _window])
                    makeDrawingOpaque(graphicsPort, rect);
                if (NSShowAllViews) {
                    [[self _borderColorForNSShowAllViews] set];
                    NSFrameRect(rect);
                }
            }

            [self unlockFocus];
        }

        displaySubviewsInRect(self, region);

        if (anySubviewShowsFocusRing(self)) {
            [self lockFocus];
            CGContextRef port = [[NSGraphicsContext currentContext] graphicsPort];

            CGContextClipToRect(port, rect);
            drawSubviewFocusRings(self, port);
            [self unlockFocus];
        }
    }

    if (softwareRoot == self) {
        if ([self canDraw]) {
            drawSoftwareLayerTree(self, rect);
            shouldFlush = YES;
        }
        softwareDisplayRoot = previousDisplayRoot;
    } else if (![NS_EXTRA(NSView, self)->_layerContext isSoftware])
        [NS_EXTRA(NSView, self)->_layerContext render];

    // Don't do anything to interfere with what will be drawn in non-debug mode
    if ([NSGraphicsContext inQuartzDebugMode] == NO) {
        // What was invalidated while the view drew stays for the next pass, as on macOS.
        // Test: tests/appkit/BackingComposition.m (checkGroup).
        if (NS_EXTRA(NSView, self)->_invalidationCount == invalidations)
            removeRectFromInvalidInVisibleRect(self, rect, visibleRect);

        // Rects being drawn are only valid while we redraw
        clearRectsBeingRedrawn(self);
    }

    if (shouldFlush) {
        [NS_EXTRA(NSView, self)->_layerContext flush];

        // We do the flushWindow here. If any of the display* methods are being
        // used, you want it to update on screen immediately. If the view
        // hierarchy is being displayed as needed at the end of an event,
        // flushing will be disabled and this will just mark the window as
        // needing flushing which will happen when all the views have finished
        // being displayed
        [[self window] flushWindow];
    }
}

// The tree of this view's software layer context changed outside a display of
// the view (a layer property, an animation frame), so the view is displayed again to compose it, where the
// tree changed: the root layer draws in the view's coordinates. What the view drew is in its layer already, so
// unless it is marked for display too it isn't drawn again, which would replace contents the app gave the layer.
// Test: tests/appkit/LayerFramePresentation.m, tests/appkit/LayerTreeDamage.m
- (void) layerContextNeedsDisplay: (CALayerContext *) context {
    if (context != NS_EXTRA(NSView, self)->_layerContext)
        return;

    BOOL drawn = !NS_EXTRA(NSView, self)->_needsDisplay;
    CGRect damage;
    if (![context takeDamage: &damage])
        [self setNeedsDisplay: YES];
    else if (!CGRectIsEmpty(damage))
        [self setNeedsDisplayInRect: NSIntegralRect(damage)];
    else
        return;
    NS_EXTRA(NSView, self)->_layerTreeOnlyNeedsComposition = drawn;
}

// Draws the view tree as -cacheDisplayInRect:toBitmapImageRep: does, in the context's current
// coordinates, which are taken to be the view's: a flipped view drawn into an unflipped context is
// flipped over its bounds. The current graphics context is the same afterwards.
- (void) displayRectIgnoringOpacity: (NSRect) rect
                          inContext: (NSGraphicsContext *) context
{
    CGContextRef port = [context graphicsPort];

    rect = NSIntersectionRect(rect, [self bounds]);
    if (port == NULL || NSIsEmptyRect(rect))
        return;

    CGContextSaveGState(port);
    if ([self isFlipped] != [context isFlipped]) {
        CGContextTranslateCTM(port, 0, NSMinY(_bounds) + NSMaxY(_bounds));
        CGContextScaleCTM(port, 1, -1);
    }

    NSObject *previousPass = maskDisplayPass;
    NSView *previousExpected = maskDisplayExpectedReceiver;
    maskDisplayPass = [[NSObject alloc] init];
    maskDisplayExpectedReceiver = nil;
    @try {
        drawViewTreeInContext(self, port, rect);
    } @finally {
        [maskDisplayPass release];
        maskDisplayPass = previousPass;
        maskDisplayExpectedReceiver = previousExpected;
        CGContextRestoreGState(port);
    }
}

- (void) drawRect: (NSRect) rect {
    // do nothing
}

- (BOOL) autoscroll: (NSEvent *) event {
    return [[self superview] autoscroll: event];
}

- (void) scrollRect: (NSRect) rect by: (NSSize) delta {
    NSPoint point = rect.origin;

    point.x += delta.width;
    point.y += delta.height;

    if ([self lockFocusIfCanDraw]) {
        NSCopyBits([self gState], rect, point);
        [self unlockFocus];
    }
}

// A view that draws its whole frame is taken to handle the clicks in it; a
// transparent one lets them through to the window background.
- (BOOL) mouseDownCanMoveWindow {
    return ![self isOpaque];
}

- (void) print: sender {
    [[NSPrintOperation printOperationWithView: self] runOperation];
}

- (void) beginDocument {
    viewBeingPrinted = self;
}

- (void) endDocument {
    viewBeingPrinted = nil;
}

- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    CGContextRef graphicsPort = NSCurrentGraphicsPort();
    CGRect mediaBox = NSMakeRect(0, 0, rect.size.width, rect.size.height);
    NSPrintInfo *printInfo = [[NSPrintOperation currentOperation] printInfo];
    NSRect imageableRect = [printInfo imageablePageBounds];
    CGAffineTransform transform = CGAffineTransformIdentity;

    [NSCurrentFocusStack() addObject: self];

    // A page of a PrintCore job is begun by the operation, in the session that owns the context; a second begin
    // would leave that page open
    if (![[NSPrintOperation currentOperation] _printCorePageIsOpen])
        CGContextBeginPage(graphicsPort, &mediaBox);
    CGContextSaveGState(graphicsPort);

    transform = CGAffineTransformIdentity;
    if ([self isFlipped]) {
        transform = CGAffineTransformMake(1, 0, 0, -1, 0,
                                          [printInfo paperSize].height);
    }

    transform = CGAffineTransformTranslate(transform, -rect.origin.x,
                                           -rect.origin.y);

    CGContextConcatCTM(graphicsPort, transform);

    [self setUpGState];
}

- (void) endPage {
    CGContextRef graphicsPort = NSCurrentGraphicsPort();

    CGContextRestoreGState(graphicsPort);
    if (![[NSPrintOperation currentOperation] _printCorePageIsOpen])
        CGContextEndPage(graphicsPort);
    [NSCurrentFocusStack() removeLastObject];
}

- (NSAttributedString *) pageHeader {
    NSUnimplementedMethod();
    return nil;
}

- (NSAttributedString *) pageFooter {
    NSUnimplementedMethod();
    return nil;
}

// The window's document's display name, else the window's title.
- (NSString *) printJobTitle {
    NSWindow *window = [self window];
    NSDocument *document = [[window windowController] document];
    if (document != nil)
        return [document displayName];
    NSString *title = [window title];
    return [title length] > 0 ? title : nil;
}

- (void) drawSheetBorderWithSize: (NSSize) size {
    NSUnimplementedMethod();
}

- (void) drawPageBorderWithSize: (NSSize) size {
    NSUnimplementedMethod();
}

- (CGFloat) widthAdjustLimit {
    return 0.5;
}

- (CGFloat) heightAdjustLimit {
    return 0.5;
}

- (void) adjustPageWidthNew: (CGFloat *) adjusted
                       left: (CGFloat) left
                      right: (CGFloat) right
                      limit: (CGFloat) limit
{
    // FIX, give subviews a chance
}

- (void) adjustPageHeightNew: (CGFloat *) adjust
                         top: (CGFloat) top
                      bottom: (CGFloat) bottom
                       limit: (CGFloat) limit
{
    // FIX, give subviews a chance
}

- (BOOL) knowsPageRange: (NSRange *) range {
    return NO;
}

- (NSPoint) locationOfPrintRect: (NSRect) rect {
    return NSZeroPoint;
}

- (NSRect) rectForPage: (NSInteger) page {
    return NSZeroRect;
}

- (NSData *) dataWithEPSInsideRect: (NSRect) rect {
    NSMutableData *result = [NSMutableData data];
    NSPrintOperation *operation =
            [NSPrintOperation EPSOperationWithView: self
                                        insideRect: rect
                                            toData: result];

    [operation runOperation];

    return result;
}

- (NSData *) dataWithPDFInsideRect: (NSRect) rect {
    NSMutableData *result = [NSMutableData data];
    NSPrintOperation *operation =
            [NSPrintOperation PDFOperationWithView: self
                                        insideRect: rect
                                            toData: result];

    [operation runOperation];

    return result;
}

- (void) writeEPSInsideRect: (NSRect) rect
               toPasteboard: (NSPasteboard *) pasteboard
{
    NSData *data = [self dataWithEPSInsideRect: rect];

    [pasteboard declareTypes: [NSArray arrayWithObject: NSPostScriptPboardType]
                       owner: nil];
    [pasteboard setData: data forType: NSPostScriptPboardType];
}

- (void) writePDFInsideRect: (NSRect) rect
               toPasteboard: (NSPasteboard *) pasteboard
{
    NSData *data = [self dataWithPDFInsideRect: rect];

    [pasteboard declareTypes: [NSArray arrayWithObject: NSPDFPboardType]
                       owner: nil];
    [pasteboard setData: data forType: NSPDFPboardType];
}

- (void) dragImage: (NSImage *) image
                at: (NSPoint) location
            offset: (NSSize) offset
             event: (NSEvent *) event
        pasteboard: (NSPasteboard *) pasteboard
            source: source
         slideBack: (BOOL) slideBack
{
    [self _dragImage: image
        atWindowLocation: [self convertPoint: location toView: nil]
                  offset: offset
                   event: event
              pasteboard: pasteboard
                  source: source
               slideBack: slideBack];
}

// Writes each item's writer to the drag pasteboard as an item of its own; the drag itself starts when the event
// handler that called this has returned
- (NSDraggingSession *) beginDraggingSessionWithItems: (NSArray<NSDraggingItem *> *) items
                                                event: (NSEvent *) event
                                               source: (id<NSDraggingSource>) source
{
    // QUIRK: an item whose dragging frame has a zero size raises NSRangeException. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2; darling's tests/collection-view.md).
    // Test: appkit-dragging-session.m test_begin_returns_session_with_pasteboard_items
    for (NSDraggingItem *item in items)
        if (NSEqualSizes([item draggingFrame].size, NSZeroSize))
            [NSException raise: NSRangeException
                        format: @"NSDraggingItem.draggingFrame cannot be set to a zero size %@",
                                NSStringFromRect([item draggingFrame])];

    // QUIRK: while a session is waiting to start or running, another one is
    // not started and nil is returned. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2): a second call made before the run
    // loop ran the first drag returns nil (an item with a zero-size frame
    // still raises first).
    // Test: tests/appkit-dragging-session.m, "a second session waits for none".
    if ([NSDraggingSession _isSessionPendingOrRunning])
        return nil;

    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSPasteboardNameDrag];
    NSMutableArray *writers = [NSMutableArray arrayWithCapacity: [items count]];
    for (NSDraggingItem *item in items)
        [writers addObject: [item item]];
    [pasteboard clearContents];
    [pasteboard writeObjects: writers];

    NSDraggingSession *session = [[NSDraggingSession alloc] _initWithItems: items
                                                                      view: self
                                                                     event: event
                                                                    source: source
                                                                pasteboard: pasteboard];
    [session _scheduleStart];
    return [session autorelease];
}

// -dragImage:at:..., with the image's corner already in the window's coordinates
- (void) _dragImage: (NSImage *) image
     atWindowLocation: (NSPoint) location
               offset: (NSSize) offset
                event: (NSEvent *) event
           pasteboard: (NSPasteboard *) pasteboard
               source: (id) source
            slideBack: (BOOL) slideBack
{
    if ([NSDraggingManager draggingManager] == nil) {
        // The window runs the drag in-process.
        [[self window] dragImage: image
                              at: location
                          offset: offset
                           event: event
                      pasteboard: pasteboard
                          source: source
                       slideBack: slideBack];
        return;
    }
    [[NSDraggingManager draggingManager] dragImage: image
                                                at: location
                                            offset: offset
                                             event: event
                                        pasteboard: pasteboard
                                            source: source
                                         slideBack: slideBack];
}

- (BOOL) dragFile: (NSString *) path
         fromRect: (NSRect) rect
        slideBack: (BOOL) slideBack
            event: (NSEvent *) event
{
    NSUnimplementedMethod();
    return NO;
}

- (BOOL) acceptsFirstResponder {
    return NO;
}

- (void) scrollWheel: (NSEvent *) event {
    NSScrollView *scrollView = [self enclosingScrollView];

    if (scrollView == nil || scrollView == self) {
        [super scrollWheel: event];
    } else {
        [scrollView scrollWheel: event];
    }
}

- (BOOL) performKeyEquivalent: (NSEvent *) event {
    int i, count = [_subviews count];

    for (i = 0; i < count; i++) {
        NSView *check = [_subviews objectAtIndex: i];

        if ([check performKeyEquivalent: event])
            return YES;
    }
    return NO;
}

- (BOOL) performMnemonic: (NSString *) string {
    NSUnimplementedMethod();
    return NO;
}

- (void) setMenu: (NSMenu *) menu {
    menu = [menu retain];
    [NS_EXTRA(NSView, self)->_menu release];
    NS_EXTRA(NSView, self)->_menu = menu;
}

// A mouse event that reaches NSView's own handler goes to the frontmost sibling behind the
// view that is hit at the event's location, so a view on top that leaves the event to its
// superclass does not keep it from what it covers. Only without such a sibling does the event
// go to the next responder. Evidence: Apple TN3212, "Adopting gesture recognizers for Sidecar
// touch support", describes this for the responder-based model
// (https://developer.apple.com/documentation/technotes/tn3212-adopting-gesture-recognizers-for-sidecar-touch-support);
// black-box observation on macOS 27.2.1 shows it for left, right and other button down, up
// and dragged events, through a chain of such views, and also when the view's next responder
// is not its superview.
// Test: Pomlet tests/appkit/MouseEventPassThrough.m.
- (BOOL) _passMouseEvent: (NSEvent *) event toUnderlappedViewWithSelector: (SEL) selector {
    NSView *superview = [self superview];
    NSWindow *window = [event window];

    if (superview == nil || [self window] == nil || (window != nil && window != [self window])) {
        return NO;
    }

    NSPoint point = [superview convertPoint: [event locationInWindow] fromView: nil];
    NSArray *siblings = [superview subviews];
    NSUInteger index = [siblings indexOfObjectIdenticalTo: self];

    if (index == NSNotFound) {
        return NO;
    }

    while (index > 0) {
        NSView *hit = [[siblings objectAtIndex: --index] hitTest: point];

        if (hit != nil) {
            [hit performSelector: selector withObject: event];
            return YES;
        }
    }
    return NO;
}

- (void) mouseDown: (NSEvent *) event {
    if (![self _passMouseEvent: event toUnderlappedViewWithSelector: _cmd]) {
        [super mouseDown: event];
    }
}

- (void) mouseUp: (NSEvent *) event {
    if (![self _passMouseEvent: event toUnderlappedViewWithSelector: _cmd]) {
        [super mouseUp: event];
    }
}

- (void) mouseDragged: (NSEvent *) event {
    if (![self _passMouseEvent: event toUnderlappedViewWithSelector: _cmd]) {
        [super mouseDragged: event];
    }
}

- (void) rightMouseUp: (NSEvent *) event {
    if (![self _passMouseEvent: event toUnderlappedViewWithSelector: _cmd]) {
        [super rightMouseUp: event];
    }
}

- (void) rightMouseDragged: (NSEvent *) event {
    if (![self _passMouseEvent: event toUnderlappedViewWithSelector: _cmd]) {
        [super rightMouseDragged: event];
    }
}

- (void) otherMouseDown: (NSEvent *) event {
    if (![self _passMouseEvent: event toUnderlappedViewWithSelector: _cmd]) {
        [super otherMouseDown: event];
    }
}

- (void) otherMouseUp: (NSEvent *) event {
    if (![self _passMouseEvent: event toUnderlappedViewWithSelector: _cmd]) {
        [super otherMouseUp: event];
    }
}

- (void) otherMouseDragged: (NSEvent *) event {
    if (![self _passMouseEvent: event toUnderlappedViewWithSelector: _cmd]) {
        [super otherMouseDragged: event];
    }
}

- (void) rightMouseDown: (NSEvent *) event {
    NSMenu *menu = [self menuForEvent: event];

    // A view with no context menu for the click leaves it to a covered view or the next responder.
    if (menu == nil) {
        if (![self _passMouseEvent: event toUnderlappedViewWithSelector: _cmd]) {
            [super rightMouseDown: event];
        }
        return;
    }
    [NSMenu popUpContextMenu: menu
                   withEvent: event
                     forView: self];
}

// default NSDraggingDestination
- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>) sender {
    return NSDragOperationNone;
}

- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) sender {
    return [sender draggingSourceOperationMask];
}

- (void) draggingExited: (id<NSDraggingInfo>) sender {
    // do nothing
}

- (BOOL) prepareForDragOperation: (id<NSDraggingInfo>) sender {
    // Apple documents prepareForDragOperation: as optional; an absent implementation
    // is treated as accepting (prepared to receive data). Return YES by default so
    // views implementing draggingEntered: and performDragOperation: accept drops.
    return YES;
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) sender {
    return NO;
}

- (void) concludeDragOperation: (id<NSDraggingInfo>) sender {
    // do nothing
}

- (NSArray *) _draggedTypes {
    return NS_EXTRA(NSView, self)->_draggedTypes;
}

- (BOOL) dragPromisedFilesOfTypes: (NSArray *) types
                         fromRect: (NSRect) rect
                           source: (id) source
                        slideBack: (BOOL) slideBack
                            event: (NSEvent *) event
{
    NSUnimplementedMethod();
    return NO;
}

- (NSPoint) convertPointFromBase: (NSPoint) aPoint; {
    return aPoint;
}

- (NSPoint) convertPointToBase: (NSPoint) aPoint; {
    return aPoint;
}

- (NSSize) convertSizeFromBase: (NSSize) aSize {
    return aSize;
}

- (NSSize) convertSizeToBase: (NSSize) aSize {
    return aSize;
}

- (NSRect) convertRectFromBase: (NSRect) aRect {
    return aRect;
}

- (NSRect) convertRectToBase: (NSRect) aRect {
    return aRect;
}

static NSRect scaleRect(NSRect rect, CGFloat scale) {
    return NSMakeRect(rect.origin.x * scale, rect.origin.y * scale,
                      rect.size.width * scale, rect.size.height * scale);
}

static CGFloat backingScaleFactor(NSView *view) {
    NSWindow *window = [view window];
    return window != nil ? [window backingScaleFactor] : 1.0;
}

- (NSRect) convertRectToBacking: (NSRect) rect {
    return scaleRect(rect, backingScaleFactor(self));
}

- (NSRect) convertRectFromBacking: (NSRect) rect {
    return scaleRect(rect, 1.0 / backingScaleFactor(self));
}

- (NSPoint) convertPointToBacking: (NSPoint) point {
    return [self convertRectToBacking: (NSRect){point, NSZeroSize}].origin;
}

- (NSPoint) convertPointFromBacking: (NSPoint) point {
    return [self convertRectFromBacking: (NSRect){point, NSZeroSize}].origin;
}

- (NSSize) convertSizeToBacking: (NSSize) size {
    return [self convertRectToBacking: (NSRect){NSZeroPoint, size}].size;
}

- (NSSize) convertSizeFromBacking: (NSSize) size {
    return [self convertRectFromBacking: (NSRect){NSZeroPoint, size}].size;
}

- (void) showDefinitionForAttributedString: (NSAttributedString *) string
                                   atPoint: (NSPoint) origin
{
    NSUnimplementedMethod();
}

// No implicit animations: a view animates only what its animations dictionary or an animation group asks for.
+ defaultAnimationForKey: (NSString *) key {
    return nil;
}

// The documented NSAnimatablePropertyContainer proxy: setting a property through it changes the view, as
// setting it on the view itself does (no animation is run, see NSAnimatorProxy).
- animator {
    return [NSAnimatorProxy animatorProxyForTarget: self];
}

- (NSDictionary *) animations {
    return NS_EXTRA(NSView, self)->_animations;
}

- animationForKey: (NSString *) key {
    return [NS_EXTRA(NSView, self)->_animations objectForKey: key];
}

- (void) setAnimations: (NSDictionary *) dictionary {
    dictionary = [dictionary copy];
    [NS_EXTRA(NSView, self)->_animations release];
    NS_EXTRA(NSView, self)->_animations = dictionary;
}

#ifdef __BLOCKS__
- (void) showDefinitionForAttributedString: (NSAttributedString *) string
                                     range: (NSRange) range
                                   options: (NSDictionary *) options
                    baselineOriginProvider:
                            (NSPoint (^)(NSRange adjustedRange)) originProvider
{
    NSUnimplementedMethod();
}
#endif

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@[%p] frame: %@>", [self class],
                                       self, NSStringFromRect(_frame)];
}

// MacOS's private debugging aid, one line per view of the subtree. It reads
// only stored state, so it does not lay out or draw. tools/app-session views calls it.
static void describeSubtree(NSView *view, NSUInteger depth, NSMutableString *result) {
    [result appendFormat: @"%*s%@ %p f=%@", (int) depth * 2, "", [view class], view,
                          NSStringFromRect([view frame])];
    if ([view isHidden])
        [result appendString: @" hidden"];
    if ([view alphaValue] < 1)
        [result appendFormat: @" alpha=%g", [view alphaValue]];
    if ([view clipsToBounds])
        [result appendString: @" clips"];
    if (![view translatesAutoresizingMaskIntoConstraints])
        [result appendString: @" autolayout"];
    if ([view isOpaque])
        [result appendString: @" opaque"];
    if (NS_EXTRA(NSView, view)->_displayCount != 0)
        [result appendFormat: @" draws=%lu last=%@", (unsigned long) NS_EXTRA(NSView, view)->_displayCount,
                              NSStringFromRect(NS_EXTRA(NSView, view)->_lastDisplayRect)];
    if ([view isKindOfClass: [NSControl class]]) {
        NSFont *font = [(NSControl *) view font];
        NSString *text = [view isKindOfClass: [NSButton class]] ? [(NSButton *) view title]
                                                                : [(NSControl *) view stringValue];

        if (font != nil)
            [result appendFormat: @" font=%@/%g", [font fontName], [font pointSize]];
        if ([text length] > 40)
            text = [[text substringToIndex: 40] stringByAppendingString: @"…"];
        if ([text length] != 0)
            [result appendFormat: @" text=\"%@\"", text];

        // A text with several fonts lists where each font starts.
        NSAttributedString *styled = [view isKindOfClass: [NSButton class]] ? nil
                                                                            : [(NSControl *) view attributedStringValue];
        NSUInteger index = 0;

        while (index < [styled length]) {
            NSRange run;
            NSFont *runFont = [styled attribute: NSFontAttributeName atIndex: index effectiveRange: &run];

            if (run.length == [styled length])
                break;
            [result appendFormat: @" run@%lu=%@/%g", (unsigned long) index, [runFont fontName], [runFont pointSize]];
            index = NSMaxRange(run);
        }
    }
    if ([view isKindOfClass: [NSTextView class]]) {
        NSTextView *textView = (NSTextView *) view;
        NSTextStorage *storage = [textView textStorage];

        if ([textView drawsBackground])
            [result appendFormat: @" background=%@", [textView backgroundColor]];
        if ([storage length] != 0)
            [result appendFormat: @" color=%@", [storage attribute: NSForegroundColorAttributeName atIndex: 0
                                                    effectiveRange: NULL]];
    }
    [result appendString: @"\n"];
    for (NSView *child in [view subviews])
        describeSubtree(child, depth + 1, result);
}

- (NSString *) _subtreeDescription {
    NSMutableString *result = [NSMutableString string];

    describeSubtree(self, 0, result);
    return result;
}

// A layer delegate's -displayLayer: gives the layer its contents. Asked by the view's own -updateLayer,
// the view draws them with -drawRect: into the layer being drawn, instead of displaying itself again,
// which would update the layer again. Otherwise a layer that needs display redisplays the view.
// Test: tests/appkit-update-layer-display-layer.m
- (void)displayLayer: (CALayer*)layer
{
    if (self == viewUpdatingLayer && layer == _layer) {
        [self drawRect: updatingLayerRect];
        return;
    }
    [self display];
}

+ (IBMetricsTable *) ibLayoutMetrics {
    NSUnimplementedMethod();
    return nil;
}

- (void) _nsib_setUsesPointIntegralizationForLayout: (BOOL) usesPointIntegralizationForLayout {
    NSUnimplementedMethod();
}

- (void) _setDefaultLayoutPriorities {
    NS_EXTRA(NSView, self)->_hasHorizontalContentHuggingPriority = NO;
    NS_EXTRA(NSView, self)->_hasVerticalContentHuggingPriority = NO;
    NS_EXTRA(NSView, self)->_horizontalContentCompressionResistancePriority = NSLayoutPriorityDefaultHigh;
    NS_EXTRA(NSView, self)->_verticalContentCompressionResistancePriority = NSLayoutPriorityDefaultHigh;
}

- (NSLayoutPriority) _defaultContentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    return NSLayoutPriorityDefaultLow;
}

- (NSLayoutPriority) contentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        if (NS_EXTRA(NSView, self)->_hasHorizontalContentHuggingPriority)
            return NS_EXTRA(NSView, self)->_horizontalContentHuggingPriority;
    } else {
        if (NS_EXTRA(NSView, self)->_hasVerticalContentHuggingPriority)
            return NS_EXTRA(NSView, self)->_verticalContentHuggingPriority;
    }
    return [self _defaultContentHuggingPriorityForOrientation: orientation];
}

- (void) setContentHuggingPriority: (NSLayoutPriority) contentHuggingPriority forOrientation: (NSLayoutConstraintOrientation) orientation {
    // Compare with the effective priority: a view without its own value
    // reports its class default, which may differ from what is stored.
    NSLayoutPriority previous = [self contentHuggingPriorityForOrientation: orientation];
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        NS_EXTRA(NSView, self)->_horizontalContentHuggingPriority = contentHuggingPriority;
        NS_EXTRA(NSView, self)->_hasHorizontalContentHuggingPriority = YES;
    } else {
        NS_EXTRA(NSView, self)->_verticalContentHuggingPriority = contentHuggingPriority;
        NS_EXTRA(NSView, self)->_hasVerticalContentHuggingPriority = YES;
    }
    // A changed priority invalidates the intrinsic size, whose constraints carry it.
    // Evidence: macOS (Pomlet tests/appkit/IntrinsicSizeCache.m, 3640fa931).
    if (previous != contentHuggingPriority) {
        [self invalidateIntrinsicContentSize];
        [[self superview] _subviewContentHuggingPriorityDidChange: self];
    }
}

- (void) _subviewContentHuggingPriorityDidChange: (NSView *) subview {
}

- (NSLayoutPriority) contentCompressionResistancePriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    if (orientation == NSLayoutConstraintOrientationHorizontal) {
        return NS_EXTRA(NSView, self)->_horizontalContentCompressionResistancePriority;
    } else {
        return NS_EXTRA(NSView, self)->_verticalContentCompressionResistancePriority;
    }
}

- (void) setContentCompressionResistancePriority: (NSLayoutPriority) contentCompressionResistancePriority forOrientation: (NSLayoutConstraintOrientation) orientation {
    NSLayoutPriority *slot = orientation == NSLayoutConstraintOrientationHorizontal
                                     ? &NS_EXTRA(NSView, self)->_horizontalContentCompressionResistancePriority
                                     : &NS_EXTRA(NSView, self)->_verticalContentCompressionResistancePriority;
    if (*slot == contentCompressionResistancePriority)
        return;
    *slot = contentCompressionResistancePriority;
    [self invalidateIntrinsicContentSize];
}

- (NSSize) intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric);
}

// What the constraint solver reads as the view's intrinsic size. It is the public size unless a view
// class has a size that is known to the layout only (NSTextField: wrapped text height).
- (NSSize) _intrinsicContentSizeForLayout {
    return [self intrinsicContentSize];
}

- (NSUserInterfaceLayoutDirection) userInterfaceLayoutDirection {
    return NS_EXTRA(NSView, self)->_hasExplicitUserInterfaceLayoutDirection
                   ? NS_EXTRA(NSView, self)->_userInterfaceLayoutDirection
                   : [NSApp userInterfaceLayoutDirection];
}

- (void) setUserInterfaceLayoutDirection:
        (NSUserInterfaceLayoutDirection) direction
{
    // QUIRK: any non-zero direction is stored as right-to-left (1), and out-of-range values do not
    // raise. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2, MAC-EVIDENCE
    // MC26.3, setting 2, 99 and -1 each read back 1).
    // Test: tests/appkit-view-layout-direction.m (out-of-range directions read back as 1)
    direction = direction != 0 ? NSUserInterfaceLayoutDirectionRightToLeft
                               : NSUserInterfaceLayoutDirectionLeftToRight;
    BOOL changed = [self userInterfaceLayoutDirection] != direction;
    NS_EXTRA(NSView, self)->_hasExplicitUserInterfaceLayoutDirection = YES;
    NS_EXTRA(NSView, self)->_userInterfaceLayoutDirection = direction;
    if (!changed)
        return;
    layoutInputsChanged(self);
    [self setNeedsDisplay: YES];
}

- (void) invalidateIntrinsicContentSize {
    // A view that is laid out with constraints has its intrinsic size taken into the layout when the
    // constraints are updated, so it is queued for an update; the next layout pass reads the size again.
    // QUIRK: a view whose autoresizing mask is translated into constraints is not queued, and
    // -needsLayout of the view and its superview does not change. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 and 10.14.4 (tier 2, MAC-EVIDENCE V619).
    // Test: tests/appkit-view-invalidate-intrinsic-size.m (flags after invalidation)
    if (![self translatesAutoresizingMaskIntoConstraints])
        NS_EXTRA(NSView, self)->_needsUpdateConstraints = YES;
    layoutInputsChanged(self);
    [[self superview] _subviewIntrinsicContentSizeDidChange: self];
}

- (void) _subviewIntrinsicContentSizeDidChange: (NSView *) subview {
}

static BOOL attributeIsOnAxis(NSLayoutAttribute attribute, NSLayoutConstraintOrientation orientation) {
    switch (attribute) {
    case NSLayoutAttributeLeft:
    case NSLayoutAttributeRight:
    case NSLayoutAttributeLeading:
    case NSLayoutAttributeTrailing:
    case NSLayoutAttributeWidth:
    case NSLayoutAttributeCenterX:
        return orientation == NSLayoutConstraintOrientationHorizontal;

    case NSLayoutAttributeTop:
    case NSLayoutAttributeBottom:
    case NSLayoutAttributeHeight:
    case NSLayoutAttributeCenterY:
    case NSLayoutAttributeLastBaseline:
    case NSLayoutAttributeFirstBaseline:
        return orientation == NSLayoutConstraintOrientationVertical;

    default:
        return NO;
    }
}

// A debugging aid: the active constraints of the view and its ancestors that place the view on the axis. The
// documentation allows leaving out constraints that move the view only through other views.
- (NSArray<NSLayoutConstraint *> *) constraintsAffectingLayoutForOrientation: (NSLayoutConstraintOrientation) orientation {
    NSMutableArray *result = [NSMutableArray array];

    for (NSView *view = self; view != nil; view = [view superview]) {
        for (NSLayoutConstraint *constraint in [view constraints]) {
            BOOL first = [constraint firstItem] == self && attributeIsOnAxis([constraint firstAttribute], orientation);
            BOOL second = [constraint secondItem] == self && attributeIsOnAxis([constraint secondAttribute], orientation);

            if ([constraint isActive] && (first || second))
                [result addObject: constraint];
        }
    }
    return result;
}

- (NSArray *) constraints {
    return NS_EXTRA(NSView, self)->_constraints ? [[NS_EXTRA(NSView, self)->_constraints copy] autorelease] : [NSArray array];
}

// Installing or removing a constraint changes the layout, not the view's own
// constraints, so it does not mark the view for a constraint update. An -updateConstraints that
// installs constraints after calling super would otherwise run again on every pass. Evidence:
// such an override in a third-party view does not repeat on macOS.
// Test: tests/appkit-view-constraint-install-update-flag.m
- (void) addConstraint: (NSLayoutConstraint *) constraint {
    if ([NS_EXTRA(NSView, self)->_constraints containsObject: constraint])
        return;
    if (NS_EXTRA(NSView, self)->_constraints == nil)
        NS_EXTRA(NSView, self)->_constraints = [[NSMutableArray alloc] init];
    [NS_EXTRA(NSView, self)->_constraints addObject: constraint];
    [constraint _attachToOwner: self];
    layoutInputsChanged(self);
}

- (void) addConstraints: (NSArray *) constraints {
    for (NSLayoutConstraint *constraint in constraints)
        [self addConstraint: constraint];
}

- (void) removeConstraint: (NSLayoutConstraint *) constraint {
    if (![NS_EXTRA(NSView, self)->_constraints containsObject: constraint])
        return;
    // Keep it alive until the owner link is cleared.
    [[constraint retain] autorelease];
    [NS_EXTRA(NSView, self)->_constraints removeObject: constraint];
    [constraint _detachFromOwner: self];
    layoutInputsChanged(self);
}

// Sent by an installed constraint whose constant or priority changed.
- (void) _layoutConstraintDidChange: (NSLayoutConstraint *) constraint {
    layoutInputsChanged(self);
}

- (void) removeConstraints: (NSArray *) constraints {
    for (NSLayoutConstraint *constraint in constraints)
        [self removeConstraint: constraint];
}

static char installedViewLayoutGuidesKey;

static NSMutableArray *installedViewLayoutGuides(NSView *view, BOOL create) {
    NSMutableArray *guides = objc_getAssociatedObject(view, &installedViewLayoutGuidesKey);
    if (guides == nil && create) {
        guides = [NSMutableArray array];
        objc_setAssociatedObject(view, &installedViewLayoutGuidesKey, guides,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return guides;
}

- (NSArray *) layoutGuides {
    NSArray *guides = installedViewLayoutGuides(self, NO);
    return guides ? [[guides copy] autorelease] : [NSArray array];
}

- (void) addLayoutGuide: (NSLayoutGuide *) guide {
    if (guide == nil) return;
    NSView *oldOwner = [guide owningView];
    if (oldOwner != nil && oldOwner != self) {
        [oldOwner removeLayoutGuide: guide];
    }
    NSMutableArray *guides = installedViewLayoutGuides(self, YES);
    if (![guides containsObject: guide]) {
        [guides addObject: guide];
        [guide setOwningView: self];
        layoutInputsChanged(self);
    }
}

- (void) removeLayoutGuide: (NSLayoutGuide *) guide {
    if (guide == nil) return;
    NSMutableArray *guides = installedViewLayoutGuides(self, NO);
    if ([guides containsObject: guide]) {
        [guides removeObject: guide];
        if ([guide owningView] == self)
            [guide setOwningView: nil];
        layoutInputsChanged(self);
    }
}

@end

@implementation NSView (NSViewGestureRecognizers)

- (NSArray *) gestureRecognizers {
    return NS_EXTRA(NSView, self)->_gestureRecognizers != nil ? [[NS_EXTRA(NSView, self)->_gestureRecognizers copy] autorelease]
                                      : [NSArray array];
}

- (void) setGestureRecognizers: (NSArray *) recognizers {
    for (NSGestureRecognizer *recognizer in [self gestureRecognizers])
        [self removeGestureRecognizer: recognizer];
    for (NSGestureRecognizer *recognizer in recognizers)
        [self addGestureRecognizer: recognizer];
}

// A recognizer belongs to one view; adding it here takes it from any other.
- (void) addGestureRecognizer: (NSGestureRecognizer *) recognizer {
    if ([recognizer view] == self)
        return;
    [[recognizer view] removeGestureRecognizer: recognizer];
    if (NS_EXTRA(NSView, self)->_gestureRecognizers == nil)
        NS_EXTRA(NSView, self)->_gestureRecognizers = [[NSMutableArray alloc] init];
    [NS_EXTRA(NSView, self)->_gestureRecognizers addObject: recognizer];
    [recognizer _setView: self];
}

- (void) removeGestureRecognizer: (NSGestureRecognizer *) recognizer {
    if ([recognizer view] != self)
        return;
    [recognizer _setView: nil];
    [NS_EXTRA(NSView, self)->_gestureRecognizers removeObjectIdenticalTo: recognizer];
}

@end

@implementation NSView (NSViewHooks)

- (void) prepareContentInRect: (NSRect) rect {
    // The recommended area is simply adopted.
    [self setPreparedContentRect: rect];
}

+ (BOOL) isCompatibleWithResponsiveScrolling {
    return YES;
}

- (NSRect) rectForSmartMagnificationAtPoint: (NSPoint) location
                                     inRect: (NSRect) visibleRect
{
    // Documented default: no suggestion, which makes the scroll view fall
    // back to its own smart magnification.
    return NSZeroRect;
}

- (BOOL) allowsVibrancy {
    return NO;
}

- (void) noteFocusRingMaskChanged {
    // Only a view that is drawing a ring has anything to redraw.
    if (focusRingViewForResponder([[self window] firstResponder]) != self)
        return;

    [self _focusRingStateChanged];
}

- (void) willOpenMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    // Notification hook; the default implementation does nothing.
}

- (void) didCloseMenu: (NSMenu *) menu withEvent: (NSEvent *) event {
    // Notification hook; the default implementation does nothing.
}

@end

@implementation NSView (NSViewLayerGeometry)

- (BOOL) layerUsesCoreImageFilters {
    return NS_EXTRA(NSView, self)->_layerUsesCoreImageFilters;
}

- (void) setLayerUsesCoreImageFilters: (BOOL) flag {
    NS_EXTRA(NSView, self)->_layerUsesCoreImageFilters = flag;
}

// A view's layer has the view's own coordinates (see configureLayerPosition()),
// so points and rects convert unchanged. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: appkit-view-geometry-api.
- (NSPoint) convertPointToLayer: (NSPoint) point {
    return point;
}

- (NSPoint) convertPointFromLayer: (NSPoint) point {
    return point;
}

- (NSSize) convertSizeToLayer: (NSSize) size {
    return size;
}

- (NSSize) convertSizeFromLayer: (NSSize) size {
    return size;
}

- (NSRect) convertRectToLayer: (NSRect) rect {
    return rect;
}

- (NSRect) convertRectFromLayer: (NSRect) rect {
    return rect;
}

@end

@implementation NSView (NSViewSafeAreas)

- (BOOL) prefersCompactControlSizeMetrics {
    return NS_EXTRA(NSView, self)->_prefersCompactControlSizeMetrics;
}

- (void) setPrefersCompactControlSizeMetrics: (BOOL) flag {
    NS_EXTRA(NSView, self)->_prefersCompactControlSizeMetrics = flag;
}

- (NSEdgeInsets) additionalSafeAreaInsets {
    return NS_EXTRA(NSView, self)->_additionalSafeAreaInsets;
}

- (void) setAdditionalSafeAreaInsets: (NSEdgeInsets) insets {
    NS_EXTRA(NSView, self)->_additionalSafeAreaInsets = insets;
    // The safe area layout guide follows the insets.
    if (NS_EXTRA(NSView, self)->_safeAreaLayoutGuide != nil)
        layoutInputsChanged(self);
}

- (NSLayoutGuide *) safeAreaLayoutGuide {
    if (NS_EXTRA(NSView, self)->_safeAreaLayoutGuide == nil) {
        _NSViewSafeAreaLayoutGuide *guide = [[_NSViewSafeAreaLayoutGuide alloc] init];
        [guide _setSafeAreaOwner: self];
        NS_EXTRA(NSView, self)->_safeAreaLayoutGuide = guide;
    }
    return NS_EXTRA(NSView, self)->_safeAreaLayoutGuide;
}

- (NSLayoutGuide *) _safeAreaLayoutGuideIfMade {
    return NS_EXTRA(NSView, self)->_safeAreaLayoutGuide;
}

- (NSEdgeInsets) safeAreaInsets {
    // No screen furniture overlaps views here, so only the additional
    // insets remain.
    return [self additionalSafeAreaInsets];
}

- (NSRect) safeAreaRect {
    NSRect rect = [self bounds];
    NSEdgeInsets insets = [self safeAreaInsets];
    rect.origin.x += insets.left;
    rect.size.width -= insets.left + insets.right;
    // The insets are given from the visual top/bottom: with a flipped view
    // the top is at the low y end.
    if ([self isFlipped]) {
        rect.origin.y += insets.top;
    } else {
        rect.origin.y += insets.bottom;
    }
    rect.size.height -= insets.top + insets.bottom;
    return rect;
}

@end

@implementation NSView (NSViewLayoutState)

- (BOOL) needsLayout {
    return NS_EXTRA(NSView, self)->_needsLayout;
}

// QUIRK: setting needsLayout or needsUpdateConstraints to NO does nothing; only
// the layout pass clears them. Evidence: macOS (Pomlet tests/appkit/PendingFlags.m).
// Test: tests/appkit-view-pending-flags.m
- (void) setNeedsLayout: (BOOL) flag {
    if (!flag)
        return;

    NS_EXTRA(NSView, self)->_needsLayout = YES;
    layoutInputsChanged(self);
}

- (BOOL) needsUpdateConstraints {
    return NS_EXTRA(NSView, self)->_needsUpdateConstraints;
}

// Asking for a constraint update does not mark the view for layout; the next
// layout pass still runs, as the layout inputs changed. Evidence: macOS (Pomlet
// tests/appkit/PendingFlags.m and StackHiddenState.m). Test: tests/appkit-view-pending-flags.m
- (void) setNeedsUpdateConstraints: (BOOL) flag {
    if (!flag)
        return;

    NS_EXTRA(NSView, self)->_needsUpdateConstraints = YES;
    layoutInputsChanged(self);
}

- (BOOL) clipsToBounds {
    return NS_EXTRA(NSView, self)->_clipsToBounds;
}

- (void) setClipsToBounds: (BOOL) flag {
    if (NS_EXTRA(NSView, self)->_clipsToBounds == flag)
        return;

    NS_EXTRA(NSView, self)->_clipsToBounds = flag;
    invalidateTransform(self);
}

- (NSRect) preparedContentRect {
    return NS_EXTRA(NSView, self)->_hasPreparedContentRect ? NS_EXTRA(NSView, self)->_preparedContentRect : [self visibleRect];
}

- (void) setPreparedContentRect: (NSRect) rect {
    NS_EXTRA(NSView, self)->_preparedContentRect = rect;
    NS_EXTRA(NSView, self)->_hasPreparedContentRect = YES;
}

- (void) updateConstraints {
    [self _updateIntrinsicSizeConstraints];
    NS_EXTRA(NSView, self)->_needsUpdateConstraints = NO;
}

// The traversals visit views through private methods, not through their public entry points.
// Evidence: macOS (Pomlet tests/appkit/ConstraintLayoutLifecycle.m, 92b0ea425).
- (void) updateConstraintsForSubtreeIfNeeded {
    [self _updateConstraintsInSubtree];
}

- (void) _updateConstraintsInSubtree {
    // Constraint updates run from descendants toward their containing view.
    // An update callback can remove or reparent a sibling. Keep the snapshot
    // alive through callbacks, but only visit children still belonging here.
    NSArray *children = [_subviews copy];
    @try {
        for (NSView *child in children) {
            if ([child superview] == self)
                [child _updateConstraintsInSubtree];
        }
    } @finally {
        [children release];
    }
    if (NS_EXTRA(NSView, self)->_needsUpdateConstraints) {
        NS_EXTRA(NSView, self)->_needsUpdateConstraints = NO;
        [self updateConstraints];
    }
}

- (void) layout {
    NS_EXTRA(NSView, self)->_needsLayout = NO;
}

- (void) _layoutSubtreeAfterUpdatingConstraints {
    if (NS_EXTRA(NSView, self)->_needsLayout) {
        NSViewController *controller = [NS_EXTRA(NSView, self)->_viewController retain];
        @try {
            [controller viewWillLayout];
            [self layout];
            [controller viewDidLayout];
        } @finally {
            [controller release];
        }
    }
    NSArray *children = [_subviews copy];
    @try {
        for (NSView *child in children) {
            if ([child superview] == self)
                [child _layoutSubtreeAfterUpdatingConstraints];
        }
    } @finally {
        [children release];
    }
}

- (BOOL) _subtreeNeedsUpdateConstraints {
    if (NS_EXTRA(NSView, self)->_needsUpdateConstraints)
        return YES;
    for (NSView *child in _subviews) {
        if ([child _subtreeNeedsUpdateConstraints])
            return YES;
    }
    return NO;
}

// A pass can invalidate constraints: a view's -layout may change what its intrinsic size depends on
// (a wrapping label setting its preferredMaxLayoutWidth from its new width is the usual case). The
// passes then repeat until nothing is invalidated, so the sizes that result from the last layout
// are applied. The count is bounded so that views that keep invalidating each other cannot hang.
//
// Nothing is done when nothing a pass reads (constraints, frames, intrinsic sizes, the view tree,
// the layout flags) changed since the last pass over this subtree, so display cycles of an idle
// window do not lay it out again.
- (void) layoutSubtreeIfNeeded {
    [self _layoutSubtreeIfNeeded];
}

// The update phase covers the whole view tree, not only the subtree laid out. Evidence: macOS
// (Pomlet tests/appkit/ConstraintLayoutLifecycle.m, 92b0ea425: laying out a child updates its superview's constraints).
- (void) _layoutSubtreeIfNeeded {
    if (DarlingLayoutLastGeneration(self, DarlingLayoutKindLayout) == DarlingLayoutGeneration(self) &&
        !NS_EXTRA(NSView, self)->_needsLayout)
        return;
    NSView *top = self;
    while ([top superview] != nil)
        top = [top superview];
    uint64_t generation = 0;
    for (int pass = 0; pass < 10; ++pass) {
        // Finish the update phase for the whole tree before laying out any view.
        [top _updateConstraintsInSubtree];
        // Changes made while the pass runs (by -layout, by observers of the new frames) are
        // laid out by the next one.
        generation = DarlingLayoutGeneration(self);
        // The receiver's own frame comes from the constraints it has in its superview, without a
        // layout of the superview. Evidence: macOS (tests/appkit/ConstraintLayoutLifecycle.m,
        // entry "childview": the child gets the width its superview's constraints give it).
        if (!DarlingLayoutIsPlacing(self))
            DarlingLayoutPlaceInSuperview(self);
        DarlingLayoutSubtree(self);
        [self _layoutSubtreeAfterUpdatingConstraints];
        if (![top _subtreeNeedsUpdateConstraints])
            break;
    }
    DarlingLayoutSetLastGeneration(self, DarlingLayoutKindLayout, generation);
}

@end

@implementation NSView (NSViewLayoutAnchors)

static id anchorForView(NSView *view, Class anchorClass, NSLayoutAttribute attribute)
{
    return [[[anchorClass alloc] initWithItem: view attribute: attribute] autorelease];
}

- (NSLayoutDimension *) widthAnchor {
    return anchorForView(self, [NSLayoutDimension class], NSLayoutAttributeWidth);
}

- (NSLayoutDimension *) heightAnchor {
    return anchorForView(self, [NSLayoutDimension class], NSLayoutAttributeHeight);
}

- (NSLayoutXAxisAnchor *) leadingAnchor {
    return anchorForView(self, [NSLayoutXAxisAnchor class], NSLayoutAttributeLeading);
}

- (NSLayoutXAxisAnchor *) trailingAnchor {
    return anchorForView(self, [NSLayoutXAxisAnchor class], NSLayoutAttributeTrailing);
}

- (NSLayoutXAxisAnchor *) leftAnchor {
    return anchorForView(self, [NSLayoutXAxisAnchor class], NSLayoutAttributeLeft);
}

- (NSLayoutXAxisAnchor *) rightAnchor {
    return anchorForView(self, [NSLayoutXAxisAnchor class], NSLayoutAttributeRight);
}

- (NSLayoutXAxisAnchor *) centerXAnchor {
    return anchorForView(self, [NSLayoutXAxisAnchor class], NSLayoutAttributeCenterX);
}

- (NSLayoutYAxisAnchor *) topAnchor {
    return anchorForView(self, [NSLayoutYAxisAnchor class], NSLayoutAttributeTop);
}

- (NSLayoutYAxisAnchor *) bottomAnchor {
    return anchorForView(self, [NSLayoutYAxisAnchor class], NSLayoutAttributeBottom);
}

- (NSLayoutYAxisAnchor *) firstBaselineAnchor {
    return anchorForView(self, [NSLayoutYAxisAnchor class], NSLayoutAttributeFirstBaseline);
}

- (NSLayoutYAxisAnchor *) lastBaselineAnchor {
    return anchorForView(self, [NSLayoutYAxisAnchor class], NSLayoutAttributeLastBaseline);
}

- (NSLayoutYAxisAnchor *) centerYAnchor {
    return anchorForView(self, [NSLayoutYAxisAnchor class], NSLayoutAttributeCenterY);
}

@end

@implementation NSView (NSViewEffectiveAppearance)

+ (NSSet *) keyPathsForValuesAffectingEffectiveAppearance {
    return [NSSet setWithObject: @"appearance"];
}

- (NSAppearance *) effectiveAppearance {
    if (NS_EXTRA(NSView, self)->_appearance != nil)
        return NS_EXTRA(NSView, self)->_appearance;
    if (_superview != nil)
        return [_superview effectiveAppearance];
    if (_window != nil)
        return [_window effectiveAppearance];
    return [NSAppearance currentAppearance];
}

@end

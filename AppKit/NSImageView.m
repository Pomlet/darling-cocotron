/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2009 Markus Hitter <mah@jump-ing.de>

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

#import "NSViewLayoutInternal.h"
#import <AppKit/NSImage.h>
#import <AppKit/NSImageCell.h>
#import <AppKit/NSImageView.h>
#import <AppKit/NSRaise.h>
#import <objc/runtime.h>
#include <math.h>

static char contentTintColorKey;

@interface NSImageCell (NSImageViewAnimates)
- (BOOL) _animates;
- (void) _setAnimates: (BOOL) animates;
@end

@implementation NSImageView

// An image view hugs like a plain view (observed on macOS 10.14.4 and 26.7.3).
- (NSLayoutPriority) _defaultContentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    return NSLayoutPriorityDefaultLow;
}


+ (Class) cellClass {
    return [NSImageCell class];
}

- initWithCoder: (NSCoder *) coder {
    self = [super initWithCoder: coder];

    if (![coder allowsKeyedCoding]) {
        // A single byte follows the control; its meaning is unknown (no accessor of the
        // view changes with it).
        char unknown;
        [coder decodeValuesOfObjCTypes: "c", &unknown];
    }
    return self;
}

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) != nil)
        [self setAnimates: YES];
    return self;
}

- (instancetype) initWithImage: (NSImage *) image {
    if ((self = [self initWithFrame: NSMakeRect(0, 0, 0, 0)]) != nil)
        [self setImage: image];
    return self;
}

// The factory requires an image. Evidence: macOS (Pomlet tests/appkit/NSImageViewSizing.m,
// 614c69845); the SDK declares the parameter nonnull.
+ (NSImageView *) imageViewWithImage: (NSImage *) image {
    NSParameterAssert(image != nil);
    return [[[self alloc] initWithImage: image] autorelease];
}

- target {
    return _target;
}

- (SEL) action {
    return _action;
}

- (void) setTarget: target {
    _target = target;
}

- (void) setAction: (SEL) action {
    _action = action;
}

- (BOOL) allowsCutCopyPaste {
    // Because cut, copy, paste isn't implemented yet ...
    return NO;
}

// The setting is kept, with a new view animating by default as on macOS (Pomlet 732db7967); an
// animated image still shows its first frame.
- (BOOL) animates {
    return [(NSImageCell *) _cell _animates];
}

- (NSImage *) image {
    return [_cell image];
}

// The color a template image is drawn in; nil for the appearance's own (Pomlet 732db7967).
// Associated, since NSImageView's layout has no room for an ivar.
- (NSColor *) contentTintColor {
    return objc_getAssociatedObject(self, &contentTintColorKey);
}

- (void) setContentTintColor: (NSColor *) color {
    objc_setAssociatedObject(self, &contentTintColorKey, color, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [self setNeedsDisplay: YES];
}

- (NSImageAlignment) imageAlignment {
    return [_cell imageAlignment];
}

- (NSImageFrameStyle) imageFrameStyle {
    return [_cell imageFrameStyle];
}

// The intrinsic size is the size of the image (zero without one), so a view that pins the image view to
// its edges is not asked for the "no preference" size of a plain cell. QUIRK: with an image frame style
// other than NSImageFrameNone the view has no intrinsic size at all (NSViewNoIntrinsicMetric in both
// dimensions). Not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2),
// identical on both; probe vd-upstream mac-probes/ua7-imageview-size.m.
// Test: tests/appkit-image-view-intrinsic-size.m (test_quirk_image_view_frame_style_has_no_intrinsic_size)
// A framed image view is laid out by the image inside its frame, 3 points in on every side. Pomlet's
// value (732db7967), not yet probed on macOS; an unframed view aligns by its bounds.
- (NSEdgeInsets) alignmentRectInsets {
    if ([self imageFrameStyle] == NSImageFrameNone)
        return [super alignmentRectInsets];
    return NSEdgeInsetsMake(3, 3, 3, 3);
}

- (NSSize) intrinsicContentSize {
    if ([self imageFrameStyle] != NSImageFrameNone)
        return NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric);

    // Whole points, rounded up. Evidence: macOS (Pomlet tests/appkit/NSImageViewSizing.m,
    // f529a9cf3: a 100.5 by 70.25 image gives 101 by 71).
    NSSize size = [[self image] size];

    return NSMakeSize(ceil(size.width), ceil(size.height));
}

- (NSImageScaling) imageScaling {
    return [_cell imageScaling];
}

- (BOOL) refusesFirstResponder {
    // we don't have an NSCell
    return YES;
}

- (BOOL) isEditable {
    return [_cell isEditable];
}

// QUIRK: a click on an image view the user cannot edit goes up the responder chain, so a container such as a
// collection view or table row under the image sees it; the image view neither tracks it nor sends its action.
// Not documented. Evidence: inference (tier 5): image views fill collection view items and table cells, and clicks
// on them select those items in common applications and Apple's Exhibition sample.
// Test: appkit-imageview-click-forwarding (quirk).
- (void) mouseDown: (NSEvent *) event {
    if (![self isEditable]) {
        [[self nextResponder] mouseDown: event];
        return;
    }
    [super mouseDown: event];
}

- (void) setAllowsCutCopyPaste: (BOOL) allow {
    if (allow != NO)
        NSUnimplementedMethod();
}

- (void) setAnimates: (BOOL) flag {
    [(NSImageCell *) _cell _setAnimates: flag];
}

- (void) setEditable: (BOOL) flag {
    [_cell setEditable: flag];
}

// The intrinsic size is invalidated only when the image or frame style changes.
// Evidence: macOS (Pomlet tests/appkit/NSImageViewSizing.m, f529a9cf3).
- (void) setImage: (NSImage *) image {
    BOOL changed = [_cell image] != image;

    [_cell setImage: image];
    if (changed)
        [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setValuePath: (NSString *) path {
    NSImage *image =
            [[[NSImage alloc] initWithContentsOfFile: path] autorelease];
    [_cell setImage: image];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setValueURL: (NSURL *) url {
    NSImage *image = [[[NSImage alloc] initWithContentsOfURL: url] autorelease];
    [_cell setImage: image];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setImageAlignment: (NSImageAlignment) alignment {
    [_cell setImageAlignment: alignment];
    [self setNeedsDisplay: YES];
}

- (void) setImageFrameStyle: (NSImageFrameStyle) frameStyle {
    BOOL changed = [_cell imageFrameStyle] != frameStyle;

    [_cell setImageFrameStyle: frameStyle];
    if (changed)
        [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setImageScaling: (NSImageScaling) scaling {
    [_cell setImageScaling: scaling];
    [self setNeedsDisplay: YES];
}

@end

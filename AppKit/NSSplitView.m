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

#import <AppKit/NSColor.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSSplitView.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSRaise.h>
#import <Foundation/NSScanner.h>
#import <Foundation/NSUserDefaults.h>
#import <AppKit/NSLayoutConstraint.h>
#import <objc/runtime.h>
#include <math.h>

NSString *const NSSplitViewDidResizeSubviewsNotification =
        @"NSSplitViewDidResizeSubviewsNotification";
NSString *const NSSplitViewWillResizeSubviewsNotification =
        @"NSSplitViewWillResizeSubviewsNotification";

@implementation NSSplitView

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
// The nib is loaded completely: the divider thickness the subviews were laid
// out for may differ from ours, in which case they are fitted to the split view.
- (void) awakeFromNib {
    if ([[self _arrangedList] count] == 0)
        return;

    CGFloat used = 0;
    NSUInteger visible = 0;

    for (NSView *subview in [self _arrangedList]) {
        if ([self isSubviewCollapsed: subview])
            continue;
        used += [self _lengthOfSubview: subview];
        visible++;
    }
    if (visible > 1)
        used += [self dividerThickness] * (visible - 1);
    if (fabs(used - ([self isVertical] ? NSWidth([self bounds]) : NSHeight([self bounds]))) > 0.5)
        [self adjustSubviews];
}

- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        [coder encodeBool: NS_EXTRA(NSSplitView, self)->_isVertical forKey: @"NSIsVertical"];
        [coder encodeInteger: NS_EXTRA(NSSplitView, self)->_dividerStyle forKey: @"NSDividerStyle"];
    }
}

// A new split view has its layout pending, and that layout arranges the panes it was given
// (Pomlet's comparison against native AppKit, 294dfcff6, docs/appkit-deferred-split-layout.md there).
- (instancetype) initWithFrame: (NSRect) frame {
    self = [super initWithFrame: frame];
    if (self != nil) {
        NS_EXTRA(NSSplitView, self)->_dividerStyle = NSSplitViewDividerStyleThick;
        [self setNeedsLayout: YES];
    }
    return self;
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        NS_EXTRA(NSSplitView, self)->_isVertical = [keyed decodeBoolForKey: @"NSIsVertical"];
        // Written for the thin and pane splitter styles; without it the
        // divider is thick, the default.
        if ([keyed containsValueForKey: @"NSDividerStyle"])
            NS_EXTRA(NSSplitView, self)->_dividerStyle = [keyed decodeIntegerForKey: @"NSDividerStyle"];
        else
            NS_EXTRA(NSSplitView, self)->_dividerStyle = NSSplitViewDividerStyleThick;
        // The subviews keep the frames they were archived with. They are not
        // all complete yet when the archive reached one of them before the
        // split view (the nib connects a subview first, and the split view is
        // decoded from its superview reference): fitting them here would lay
        // out a subview whose frame is still empty. -awakeFromNib fits them
        // once the whole nib is loaded.
    } else {
        // The delegate (a one-object group up to version 16), and from version 348 a
        // byte whose bit 0 is the vertical flag (its other bits do not change the
        // divider style: that is not archived).
        NSInteger version = [coder versionForClassName: @"NSSplitView"];
        id delegate = nil;
        char flags = 0;

        if (version <= 16) {
            [coder decodeValuesOfObjCTypes: "@", &delegate];
            [delegate autorelease];
        } else {
            delegate = [coder decodeObject];
        }
        if (version >= 348) {
            [coder decodeValueOfObjCType: @encode(char) at: &flags];
        }
        NS_EXTRA(NSSplitView, self)->_isVertical = (flags & 1) ? YES : NO;
        NS_EXTRA(NSSplitView, self)->_dividerStyle = NSSplitViewDividerStyleThick;
        [self setDelegate: delegate];
    }

    return self;
}

- (void) dealloc {
    [NS_EXTRA(NSSplitView, self)->_autosaveName release];
    [NS_EXTRA(NSSplitView, self)->_explicitArranged release];
    NS_EXTRA_FREE(NSSplitView, self);
    [super dealloc];
}

- (id) delegate {
    return NS_EXTRA(NSSplitView, self)->_delegate;
}

- (BOOL) isVertical {
    return NS_EXTRA(NSSplitView, self)->_isVertical;
}

- (void) _postNoteWillResize {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSSplitViewWillResizeSubviewsNotification
                          object: self];
}

- (void) _postNoteDidResize {
    [self _autosaveSubviewLayoutIfNecessary];
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSSplitViewDidResizeSubviewsNotification
                          object: self];
}

- (void) setDelegate: (id) delegate {
    if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector(splitViewDidResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                removeObserver: NS_EXTRA(NSSplitView, self)->_delegate
                          name: NSSplitViewDidResizeSubviewsNotification
                        object: self];
    if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector(splitViewWillResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                removeObserver: NS_EXTRA(NSSplitView, self)->_delegate
                          name: NSSplitViewWillResizeSubviewsNotification
                        object: self];

    NS_EXTRA(NSSplitView, self)->_delegate = delegate;

    if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector(splitViewDidResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                addObserver: NS_EXTRA(NSSplitView, self)->_delegate
                   selector: @selector(splitViewDidResizeSubviews:)
                       name: NSSplitViewDidResizeSubviewsNotification
                     object: self];
    if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector(splitViewWillResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                addObserver: NS_EXTRA(NSSplitView, self)->_delegate
                   selector: @selector(splitViewWillResizeSubviews:)
                       name: NSSplitViewWillResizeSubviewsNotification
                     object: self];
}

- (void) setVertical: (BOOL) flag {
    if (NS_EXTRA(NSSplitView, self)->_isVertical == flag) {
        // Don't do unneccessary work
        return;
    }
    NS_EXTRA(NSSplitView, self)->_isVertical = flag;
    [self setNeedsUpdateConstraints: YES];

    // Now get the split axis sorted
    [self adjustSubviews];
}

- (BOOL) isFlipped {
    return YES;
}

- (BOOL) isSubviewCollapsed: (NSView *) subview {

    /* From Apple's header comments:
     * Collapsed subviews are hidden but retained by the split view.
     * Collapsing of a subview will not change its bounds, but may set its frame
     * to zero pixels high (in horizontal split views) or zero pixels wide
     * (vertical).
     */
    return [subview isHidden];
}

- (void) setDividerStyle: (NSSplitViewDividerStyle) style {
    NS_EXTRA(NSSplitView, self)->_dividerStyle = style;
    [self setNeedsUpdateConstraints: YES];
    [self setNeedsDisplay: YES];
}

- (NSSplitViewDividerStyle) dividerStyle {
    return NS_EXTRA(NSSplitView, self)->_dividerStyle;
}

// The autosaved layout is the one macOS writes, a defaults array under "NSSplitView Subview
// Frames <name>" with one "x, y, width, height, hidden, NO" record per pane, so a layout saved by either reads in
// the other. Evidence: macOS (Pomlet tests/appkit/SplitViewAutosave.m, 7cac37ca3).
static NSString *autosaveKey(NSString *name) {
    return [@"NSSplitView Subview Frames " stringByAppendingString: name];
}

- (CGFloat) _lengthOfSubview: (NSView *) view {
    if ([self isSubviewCollapsed: view])
        return 0;
    return [self isVertical] ? NSWidth([view frame]) : NSHeight([view frame]);
}

- (NSString *) autosaveName {
    return NS_EXTRA(NSSplitView, self)->_autosaveName;
}

- (void) setAutosaveName: (NSString *) name {
    if ([name length] == 0)
        name = nil;
    name = [name copy];
    [NS_EXTRA(NSSplitView, self)->_autosaveName release];
    NS_EXTRA(NSSplitView, self)->_autosaveName = name;
    [self _restoreDividerPositions];
}

- (void) _restoreDividerPositions {
    NSArray *panes = [self _arrangedList];
    NSArray *saved;

    if (NS_EXTRA(NSSplitView, self)->_autosaveName == nil)
        return;
    saved = [[NSUserDefaults standardUserDefaults]
            arrayForKey: autosaveKey(NS_EXTRA(NSSplitView, self)->_autosaveName)];
    if ([saved count] == 0 || [saved count] != [panes count])
        return;

    // Every record is checked before any pane moves; another program may have written the defaults.
    NSMutableArray *frames = [NSMutableArray array];
    NSMutableArray *hidden = [NSMutableArray array];

    for (id record in saved) {
        if (![record isKindOfClass: [NSString class]])
            return;

        NSArray *parts = [record componentsSeparatedByString: @","];
        double values[4];

        if ([parts count] != 6)
            return;
        for (NSUInteger i = 0; i < 4; i++) {
            NSScanner *scanner = [NSScanner scannerWithString: [parts objectAtIndex: i]];

            if (![scanner scanDouble: &values[i]] || ![scanner isAtEnd] || !isfinite(values[i]))
                return;
        }
        if (values[2] < 0 || values[3] < 0)
            return;
        [frames addObject: [NSValue valueWithRect: NSMakeRect(values[0], values[1], values[2], values[3])]];
        [hidden addObject: [NSNumber numberWithBool: [[parts objectAtIndex: 4] boolValue]]];
    }

    for (NSUInteger i = 0; i < [panes count]; i++) {
        NSView *pane = [panes objectAtIndex: i];

        [pane setFrame: [[frames objectAtIndex: i] rectValue]];
        [pane setHidden: [[hidden objectAtIndex: i] boolValue]];
    }
    [self setNeedsDisplay: YES];
}

- (void) _autosaveSubviewLayoutIfNecessary {
    NSArray *panes = [self _arrangedList];
    NSMutableArray *saved;

    if (NS_EXTRA(NSSplitView, self)->_autosaveName == nil || [panes count] == 0)
        return;
    saved = [NSMutableArray array];
    for (NSView *pane in panes) {
        NSRect frame = [pane frame];

        [saved addObject: [NSString stringWithFormat: @"%f, %f, %f, %f, %@, NO",
                frame.origin.x, frame.origin.y, frame.size.width, frame.size.height,
                [pane isHidden] ? @"YES" : @"NO"]];
    }
    [[NSUserDefaults standardUserDefaults] setObject: saved
                                              forKey: autosaveKey(NS_EXTRA(NSSplitView, self)->_autosaveName)];
}

static const char holdingPriorityKey;
static const char preferredLengthKey;

// The length the constraint-based layout keeps for a subview: its length when it
// was arranged, and after that the length the user (or the API) last gave it.
- (CGFloat) _preferredLengthOfSubview: (NSView *) subview {
    NSNumber *length = objc_getAssociatedObject(subview, &preferredLengthKey);

    if (length != nil)
        return [length doubleValue];
    return [self isVertical] ? NSWidth([subview frame]) : NSHeight([subview frame]);
}

- (void) _recordPreferredLengthOfSubview: (NSView *) subview {
    CGFloat length = [self isVertical] ? NSWidth([subview frame]) : NSHeight([subview frame]);

    objc_setAssociatedObject(subview, &preferredLengthKey, [NSNumber numberWithDouble: length], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void) _recordPreferredLengths {
    NSView *subview;

    for (subview in [self _arrangedList])
        if (![self isSubviewCollapsed: subview])
            [self _recordPreferredLengthOfSubview: subview];
}

- (NSLayoutPriority) _holdingPriorityOfSubview: (NSView *) subview {
    NSNumber *priority = objc_getAssociatedObject(subview, &holdingPriorityKey);

    return priority != nil ? [priority floatValue] : NSLayoutPriorityDefaultLow;
}

// When the split view changes size and the visible arranged subviews do not
// all hold their size equally, the subviews with the lowest holding priority
// absorb the change first (in proportion to their current lengths), up to the
// point where they are empty; what is left over passes on to the next higher
// priority (only for constraint-based layout, see below). Returns the new length of every visible arranged subview, or nil
// when all of them have the same priority (then the proportional resize
// applies).
- (NSArray *) _lengthsByHoldingPriorityForTotal: (CGFloat) total {
    NSMutableArray *visible = [NSMutableArray array];
    NSView *subview;

    for (subview in [self _arrangedList])
        if (![self isSubviewCollapsed: subview])
            [visible addObject: subview];

    NSUInteger i, count = [visible count];
    BOOL differs = NO;
    BOOL constraintBased = ![self translatesAutoresizingMaskIntoConstraints];

    // QUIRK: holding priorities only count when the split view and its
    // subviews are laid out by constraints; a frame-based split view resizes
    // its subviews proportionally whatever the priorities are. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2), recorded in the V605 section of
    // MAC-EVIDENCE.md. Test: appkit-split-view-holding-priority.m
    // (frame-based part and constraint-based part).
    if (!constraintBased)
        return nil;
    constraintBased = NO;
    for (i = 0; i < count; i++)
        if (![[visible objectAtIndex: i] translatesAutoresizingMaskIntoConstraints])
            constraintBased = YES;
    if (!constraintBased)
        return nil;

    for (i = 1; i < count; i++)
        if ([self _holdingPriorityOfSubview: [visible objectAtIndex: i]] !=
            [self _holdingPriorityOfSubview: [visible objectAtIndex: 0]])
            differs = YES;
    if (!differs)
        return nil;

    CGFloat lengths[count], priorities[count], before = 0;
    BOOL done[count];

    for (i = 0; i < count; i++) {
        NSRect frame = [[visible objectAtIndex: i] frame];

        lengths[i] = [self isVertical] ? NSWidth(frame) : NSHeight(frame);
        priorities[i] = [self _holdingPriorityOfSubview: [visible objectAtIndex: i]];
        done[i] = NO;
        before += lengths[i];
    }

    CGFloat remaining = total - before;

    for (NSUInteger pass = 0; pass < count && fabs(remaining) >= 1; pass++) {
        CGFloat lowest = 0, groupLength = 0;
        BOOL found = NO;

        for (i = 0; i < count; i++)
            if (!done[i] && (!found || priorities[i] < lowest)) {
                lowest = priorities[i];
                found = YES;
            }
        for (i = 0; i < count; i++)
            if (!done[i] && priorities[i] == lowest) {
                groupLength += lengths[i];
                done[i] = YES;
            }
        if (groupLength <= 0)
            continue;

        CGFloat newLength = MAX(0, groupLength + remaining), assigned = 0;
        NSInteger last = -1;

        for (i = 0; i < count; i++)
            if (priorities[i] == lowest) {
                lengths[i] = floor(lengths[i] * newLength / groupLength);
                assigned += lengths[i];
                last = i;
            }
        lengths[last] += newLength - assigned;
        remaining -= newLength - groupLength;
    }

    NSMutableArray *result = [NSMutableArray arrayWithCapacity: count];

    for (i = 0; i < count; i++)
        [result addObject: [NSNumber numberWithDouble: lengths[i]]];
    return result;
}

// Lays the arranged subviews out along the split axis (x for vertical split
// views, y otherwise) so that they and the dividers fill the split view, and
// sizes them across it to the split view's bounds.
//
// The visible subviews keep the proportions of their lengths, as AppKit
// documents for adjustSubviews. Each subview ends where the running sum of
// the lengths before it ends, scaled to the space and rounded to the nearest
// point (half points up), so the rounding never builds up and the last subview
// ends at the far edge. A divider follows every arranged subview but the last,
// hidden (collapsed) ones included; a hidden subview takes no space and keeps
// its frame. When no visible subview has a length, two share the space
// equally, and of three or more the first and last stay empty while the ones
// between share it (Pomlet's comparison against native AppKit for two to five
// panes, docs/appkit-zero-split-panes.md there). Constraint-based split views
// whose subviews hold their lengths at different priorities use those
// priorities instead (-_lengthsByHoldingPriorityForTotal:).
//
// QUIRK: the rounding to the nearest point of the running sum and the divider
// kept for hidden subviews are not documented. Evidence: black-box observation
// of adjustSubviews and of split view resizing on macOS 10.14.4 and 26.7.3
// (tier 2; both agree), probes mac-probes/aqua-metric-followups.m and -2.m of
// the research notes: two 40-point subviews in a 100-point split view become
// 46 and 45 points with the thick divider, 50 and 49 with the thin one.
// Test: appkit-split-view-proportional.m (test_quirk_rounding,
// test_quirk_hidden_subviews)
// The delegate may keep subviews at their size while the frame-based split view resizes; the others share the rest in
// proportion to their lengths. Returns the length of every visible arranged subview, or nil when the delegate keeps
// none, all, or more than fits (then every subview resizes, as the documentation allows to avoid an invalid layout).
// Test: appkit-split-view-delegate-sizing.m
- (NSArray *) _lengthsKeepingSubviewsForTotal: (CGFloat) total {
    id delegate = NS_EXTRA(NSSplitView, self)->_delegate;

    if (![delegate respondsToSelector: @selector(splitView:shouldAdjustSizeOfSubview:)])
        return nil;

    BOOL vertical = [self isVertical];
    NSMutableArray *visible = [NSMutableArray array];
    NSMutableIndexSet *kept = [NSMutableIndexSet indexSet];
    CGFloat keptLength = 0, flexibleLength = 0;

    for (NSView *subview in [self _arrangedList]) {
        if ([self isSubviewCollapsed: subview])
            continue;
        CGFloat length = MAX(0, vertical ? NSWidth([subview frame]) : NSHeight([subview frame]));

        if (![delegate splitView: self shouldAdjustSizeOfSubview: subview]) {
            [kept addIndex: [visible count]];
            keptLength += length;
        } else
            flexibleLength += length;
        [visible addObject: subview];
    }
    if ([kept count] == 0 || [kept count] == [visible count] || keptLength > total)
        return nil;

    NSMutableArray *lengths = [NSMutableArray array];
    NSUInteger i, flexibleCount = [visible count] - [kept count], flexibleIndex = 0;
    CGFloat space = total - keptLength, sum = 0, end = 0;

    for (i = 0; i < [visible count]; i++) {
        NSView *subview = [visible objectAtIndex: i];
        CGFloat length = MAX(0, vertical ? NSWidth([subview frame]) : NSHeight([subview frame]));

        if (![kept containsIndex: i]) {
            CGFloat newEnd;

            ++flexibleIndex;
            sum += flexibleLength > 0 ? length : 1;
            newEnd = flexibleIndex == flexibleCount
                             ? space
                             : floor(sum * space / (flexibleLength > 0 ? flexibleLength : flexibleCount) + 0.5);
            length = MAX(0, newEnd - end);
            end = newEnd;
        }
        [lengths addObject: [NSNumber numberWithDouble: length]];
    }
    return lengths;
}

- (void) _adjustSubviewLengths {
    BOOL vertical = [self isVertical];
    NSArray *arranged = [self _arrangedList];
    NSRect bounds = [self bounds];
    CGFloat start = vertical ? NSMinX(bounds) : NSMinY(bounds);
    CGFloat thickness = [self dividerThickness];
    NSUInteger i, count = [arranged count], visibleCount = 0;
    CGFloat total = 0;

    for (i = 0; i < count; i++) {
        NSView *subview = [arranged objectAtIndex: i];

        if ([self isSubviewCollapsed: subview])
            continue;
        ++visibleCount;
        total += MAX(0, vertical ? NSWidth([subview frame]) : NSHeight([subview frame]));
    }
    if (visibleCount == 0)
        return;

    CGFloat space = MAX(0, (vertical ? NSWidth(bounds) : NSHeight(bounds)) - thickness * (count - 1));
    NSArray *held = total > 0 ? [self _lengthsByHoldingPriorityForTotal: space] : nil;
    if (held == nil && total > 0 && [self translatesAutoresizingMaskIntoConstraints])
        held = [self _lengthsKeepingSubviewsForTotal: space];
    NSUInteger visibleIndex = 0;
    NSUInteger sharing = visibleCount > 2 ? visibleCount - 2 : visibleCount;
    CGFloat sum = 0, end = 0, position = start;

    for (i = 0; i < count; i++) {
        NSView *subview = [arranged objectAtIndex: i];

        if (![self isSubviewCollapsed: subview]) {
            CGFloat length;

            ++visibleIndex;
            if (held != nil) {
                length = [[held objectAtIndex: visibleIndex - 1] doubleValue];
            } else {
                CGFloat newEnd;

                if (total > 0)
                    sum += MAX(0, vertical ? NSWidth([subview frame]) : NSHeight([subview frame]));
                else if (visibleCount <= 2 || (visibleIndex > 1 && visibleIndex < visibleCount))
                    sum += 1;
                newEnd = visibleIndex == visibleCount
                                 ? space
                                 : floor(sum * space / (total > 0 ? total : sharing) + 0.5);
                length = MAX(0, newEnd - end);
                end = newEnd;
            }
            if (visibleIndex == visibleCount)
                length = MAX(0, start + (vertical ? NSWidth(bounds) : NSHeight(bounds)) - position);

            NSRect frame = bounds;

            if (vertical) {
                frame.origin.x = position;
                frame.size.width = length;
            } else {
                frame.origin.y = position;
                frame.size.height = length;
            }
            [subview setFrame: frame];
            position += length;
        }
        if (i + 1 < count)
            position = MIN(start + (vertical ? NSWidth(bounds) : NSHeight(bounds)), position + thickness);
    }
}

/**
 * Apple says this method sets the frames of the split view's subviews so that
 * they, plus the dividers, fill the split view. The default implementation of
 * this method resizes all of the subviews proportionally so that the ratio of
 * heights (in the horizontal split view case) or widths (in the vertical split
 * view case) doesn't change, even though the absolute sizes of the subviews do
 * change. This message should be sent to split views from which subviews have
 * been added or removed, to reestablish the consistency of subview placement.
 */
- (void) adjustSubviews {

    if ([[self _arrangedList] count] == 0) {
        return;
    }

    [self _postNoteWillResize];

    [self _adjustSubviewLengths];
    [self setNeedsDisplay: YES];
    [self _postNoteDidResize];
}

// The thicknesses of the divider styles, as macOS 10.14.4 and 26.7.3 report
// them.
- (CGFloat) dividerThickness {
    switch (NS_EXTRA(NSSplitView, self)->_dividerStyle) {
    case NSSplitViewDividerStyleThin:
        return 1;
    case NSSplitViewDividerStylePaneSplitter:
        return 10;
    default:
        return 9;
    }
}

// Thin dividers are a faint line; thick and pane splitter dividers have a clear divider color, so a thick
// divider shows only its dimple unless a subclass gives it a color. A pane splitter is drawn opaque,
// whatever the divider color.
// QUIRK: the divider color of thick and pane splitter dividers is not documented. Evidence: black-box
// observation on macOS 10.14.4 (tier 2), probes mac-probes/aqua-scroller-divider.m and -mixed.m: dividerColor
// is a clear color for both, and drawDividerInRect: fills a thick divider with an overridden red dividerColor
// but not a pane splitter. Test: tests/appkit-split-view-divider-drawing.m
- (NSColor *) dividerColor {
    if (NS_EXTRA(NSSplitView, self)->_dividerStyle == NSSplitViewDividerStyleThin)
        return [NSColor separatorColor];
    return [NSColor clearColor];
}

// The dimple is a disc 6 points across in the middle of the divider, its position rounded down in window
// coordinates.
// QUIRK: same evidence as -dividerColor. Test: tests/appkit-split-view-divider-drawing.m (test_quirk_dimple)
- (NSRect) _dimpleRectInDividerRect: (NSRect) rect {
    const CGFloat size = 6;
    NSRect dimple = NSMakeRect(NSMidX(rect) - size / 2, NSMidY(rect) - size / 2, size, size);
    NSRect base = [self convertRect: dimple toView: nil];

    base.origin.x = floor(base.origin.x + 0.001);
    base.origin.y = floor(base.origin.y + 0.001);
    base.size = NSMakeSize(size, size);
    return [self convertRect: base fromView: nil];
}

- (void) drawDividerInRect: (NSRect) rect {
    NSSplitViewDividerStyle style = NS_EXTRA(NSSplitView, self)->_dividerStyle;

    if (style == NSSplitViewDividerStylePaneSplitter) {
        [[self graphicsStyle] drawSplitViewPaneSplitterInRect: rect
                                                     vertical: [self isVertical]
                                                      flipped: [self isFlipped]];
    } else {
        [[self dividerColor] setFill];
        NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
        // A thin divider is a line, without the dimple.
        if (style == NSSplitViewDividerStyleThin)
            return;
    }

    [[self graphicsStyle] drawSplitViewDimpleInRect: [self _dimpleRectInDividerRect: rect]
                                            flipped: [self isFlipped]];
}

#pragma mark Arranged subviews

// All the subviews are arranged unless -setArrangesAllSubviews: was given NO;
// then only the views added through -addArrangedSubview: and
// -insertArrangedSubview:atIndex: (and those that were arranged when the
// flag was cleared) are laid out.
- (NSArray *) _arrangedList {
    if (NS_EXTRA(NSSplitView, self)->_arrangesOnlyExplicit) {
        NSMutableArray *list = NS_EXTRA(NSSplitView, self)->_explicitArranged;
        NSUInteger i = [list count];

        while (i-- > 0)
            if ([[list objectAtIndex: i] superview] != self)
                [list removeObjectAtIndex: i];
        return list;
    }
    return _subviews;
}

- (NSArray *) arrangedSubviews {
    return [NSArray arrayWithArray: [self _arrangedList]];
}

- (BOOL) arrangesAllSubviews {
    return !NS_EXTRA(NSSplitView, self)->_arrangesOnlyExplicit;
}

- (void) setArrangesAllSubviews: (BOOL) flag {
    if (flag == [self arrangesAllSubviews])
        return;
    if (flag) {
        NS_EXTRA(NSSplitView, self)->_arrangesOnlyExplicit = NO;
        [NS_EXTRA(NSSplitView, self)->_explicitArranged release];
        NS_EXTRA(NSSplitView, self)->_explicitArranged = nil;
    } else {
        NS_EXTRA(NSSplitView, self)->_explicitArranged = [[NSMutableArray alloc] initWithArray: _subviews];
        NS_EXTRA(NSSplitView, self)->_arrangesOnlyExplicit = YES;
    }
}

- (void) insertArrangedSubview: (NSView *) view atIndex: (NSInteger) index {
    NSMutableArray *explicit = NS_EXTRA(NSSplitView, self)->_explicitArranged;
    NSArray *arranged = [self _arrangedList];

    if (index < 0 || (NSUInteger) index > [arranged count])
        [NSException raise: NSRangeException
                    format: @"Index %ld beyond the %lu arranged subviews",
                            (long) index, (unsigned long) [arranged count]];

    // The view goes in front of the subview currently at that index
    NSView *before = (NSUInteger) index < [arranged count] ? [arranged objectAtIndex: index] : nil;

    [self _recordPreferredLengthOfSubview: view];
    if (explicit != nil)
        [explicit removeObjectIdenticalTo: view];
    // With only explicit panes, moving a subview in the arrangement keeps its place among
    // the subviews. Evidence: Apple, insertArrangedSubview(_:at:): "This change doesn't affect the view's
    // index in the split view's subviews array."
    if (explicit == nil || [view superview] != self) {
        if (before != nil)
            [super addSubview: view positioned: NSWindowBelow relativeTo: before];
        else
            [super addSubview: view];
    }
    if (explicit != nil)
        [explicit insertObject: view atIndex: MIN((NSUInteger) index, [explicit count])];
    [self setNeedsUpdateConstraints: YES];
    [self adjustSubviews];
}

- (void) addArrangedSubview: (NSView *) view {
    [self insertArrangedSubview: view atIndex: [[self _arrangedList] count]];
}

// Removes the view from the arrangement. With all subviews arranged that
// takes it out of the split view; otherwise it stays a (now unmanaged) subview.
- (void) removeArrangedSubview: (NSView *) view {
    if (![self arrangesAllSubviews]) {
        [NS_EXTRA(NSSplitView, self)->_explicitArranged removeObjectIdenticalTo: view];
        [self setNeedsUpdateConstraints: YES];
        [self adjustSubviews];
    } else if ([view superview] == self) {
        [view removeFromSuperview];
        [self setNeedsUpdateConstraints: YES];
        [self adjustSubviews];
    }
}

// An index outside the arranged subviews reads as the default priority and
// is ignored when setting.
- (NSLayoutPriority) holdingPriorityForSubviewAtIndex: (NSInteger) index {
    NSArray *arranged = [self _arrangedList];

    if (index < 0 || (NSUInteger) index >= [arranged count])
        return NSLayoutPriorityDefaultLow;
    return [self _holdingPriorityOfSubview: [arranged objectAtIndex: index]];
}

- (void) setHoldingPriority: (NSLayoutPriority) priority forSubviewAtIndex: (NSInteger) index {
    NSArray *arranged = [self _arrangedList];

    if (index < 0 || (NSUInteger) index >= [arranged count])
        return;
    objc_setAssociatedObject([arranged objectAtIndex: index], &holdingPriorityKey,
                             [NSNumber numberWithFloat: priority],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _recordPreferredLengths];
    [self setNeedsUpdateConstraints: YES];
}

// Adding a subview leaves the frames alone; adjustSubviews (or a resize of the
// split view) lays the subviews out, as on macOS 10.14.4 and 26.7.3.
- (void) addSubview: (NSView *) view {
    [self _recordPreferredLengthOfSubview: view];
    [super addSubview: view];
    [self setNeedsUpdateConstraints: YES];
}

static const char arrangedConstraintsKey;

// When every visible arranged subview is laid out by constraints, the split view
// provides the constraints that arrange them: the subviews follow one another
// along the split axis separated by the divider thickness, fill the split view
// across it, and keep their current length at their holding priority. The
// subviews with the lowest holding priority are tied to each other in proportion
// to their current lengths and take up what the others do not hold. The tie stays
// below the priority at which a window resists resizing: it shares out the room
// the split view has, and must not make the window grow or shrink to the lengths
// the panes had when they were added.
- (void) updateConstraints {
    NSArray *old = objc_getAssociatedObject(self, &arrangedConstraintsKey);

    if (old != nil) {
        [self removeConstraints: old];
        objc_setAssociatedObject(self, &arrangedConstraintsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    NSMutableArray *visible = [NSMutableArray array];
    NSView *subview;
    BOOL allConstrained = YES;

    // The split view switches its arranged subviews to constraint-based layout when
    // the split view or any of them takes part in Auto Layout: a subview that
    // already opted out, or one that carries constraints of its own. Otherwise
    // they stay frame-based.
    BOOL constraintBased = ![self translatesAutoresizingMaskIntoConstraints];

    for (subview in [self _arrangedList]) {
        if ([self isSubviewCollapsed: subview])
            continue;
        [visible addObject: subview];
        if (![subview translatesAutoresizingMaskIntoConstraints] || [[subview constraints] count] > 0)
            constraintBased = YES;
    }
    if (constraintBased) {
        for (subview in visible)
            [subview setTranslatesAutoresizingMaskIntoConstraints: NO];
    } else {
        allConstrained = NO;
    }

    NSUInteger i, count = [visible count];

    if (count > 0 && allConstrained) {
        NSMutableArray *created = [NSMutableArray array];
        BOOL vertical = [self isVertical];
        NSLayoutAttribute startEdge = vertical ? NSLayoutAttributeLeft : NSLayoutAttributeTop;
        NSLayoutAttribute endEdge = vertical ? NSLayoutAttributeRight : NSLayoutAttributeBottom;
        NSLayoutAttribute crossStart = vertical ? NSLayoutAttributeTop : NSLayoutAttributeLeft;
        NSLayoutAttribute crossEnd = vertical ? NSLayoutAttributeBottom : NSLayoutAttributeRight;
        NSLayoutAttribute length = vertical ? NSLayoutAttributeWidth : NSLayoutAttributeHeight;
        CGFloat thickness = [self dividerThickness];
        NSLayoutPriority lowest = NSLayoutPriorityRequired;
        NSLayoutPriority tiePriority = NSLayoutPriorityWindowSizeStayPut - 100;
        NSView *tieAnchor = nil;
        CGFloat tieAnchorLength = 0;

        for (subview in visible) {
            NSLayoutPriority priority = [self _holdingPriorityOfSubview: subview];

            if (priority < lowest)
                lowest = priority;
        }

        for (i = 0; i < count; ++i) {
            subview = [visible objectAtIndex: i];
            CGFloat subviewLength = [self _preferredLengthOfSubview: subview];
            NSLayoutPriority priority = [self _holdingPriorityOfSubview: subview];

            [created addObject: [NSLayoutConstraint constraintWithItem: subview attribute: startEdge relatedBy: NSLayoutRelationEqual
                                                                toItem: i == 0 ? (id) self : [visible objectAtIndex: i - 1]
                                                             attribute: i == 0 ? startEdge : endEdge
                                                            multiplier: 1 constant: i == 0 ? 0 : thickness]];
            [created addObject: [NSLayoutConstraint constraintWithItem: subview attribute: crossStart relatedBy: NSLayoutRelationEqual
                                                                toItem: self attribute: crossStart multiplier: 1 constant: 0]];
            [created addObject: [NSLayoutConstraint constraintWithItem: subview attribute: crossEnd relatedBy: NSLayoutRelationEqual
                                                                toItem: self attribute: crossEnd multiplier: 1 constant: 0]];
            if (i == count - 1)
                [created addObject: [NSLayoutConstraint constraintWithItem: subview attribute: endEdge relatedBy: NSLayoutRelationEqual
                                                                    toItem: self attribute: endEdge multiplier: 1 constant: 0]];

            if (priority > lowest) {
                NSLayoutConstraint *hold = [NSLayoutConstraint constraintWithItem: subview attribute: length relatedBy: NSLayoutRelationEqual
                                                                           toItem: nil attribute: NSLayoutAttributeNotAnAttribute
                                                                       multiplier: 1 constant: subviewLength];
                [hold setPriority: priority];
                [created addObject: hold];
            } else if (tieAnchor == nil) {
                tieAnchor = subview;
                tieAnchorLength = subviewLength;
            } else {
                // equal shares when either has no length yet
                CGFloat ratio = tieAnchorLength > 0 && subviewLength > 0 ? subviewLength / tieAnchorLength : 1;
                NSLayoutConstraint *tie = [NSLayoutConstraint constraintWithItem: subview attribute: length relatedBy: NSLayoutRelationEqual
                                                                          toItem: tieAnchor attribute: length
                                                                      multiplier: ratio constant: 0];
                [tie setPriority: tiePriority];
                [created addObject: tie];
            }
        }
        [self addConstraints: created];
        objc_setAssociatedObject(self, &arrangedConstraintsKey, created, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [super updateConstraints];
}

// A layout asked for with -setNeedsLayout: (as a new split view's is) arranges the panes of a
// frame-based split view, before its children are laid out. Adding a pane only asks for updated
// constraints, which does not arrange them. With constraints, the arrangement is already in those
// from -updateConstraints.
- (void) setNeedsLayout: (BOOL) flag {
    [super setNeedsLayout: flag];
    if (flag)
        NS_EXTRA(NSSplitView, self)->_adjustsOnLayout = YES;
}

- (void) layout {
    [super layout];
    if (!NS_EXTRA(NSSplitView, self)->_adjustsOnLayout)
        return;
    NS_EXTRA(NSSplitView, self)->_adjustsOnLayout = NO;
    if (objc_getAssociatedObject(self, &arrangedConstraintsKey) == nil)
        [self adjustSubviews];
}

- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    NSSize size = [self bounds].size;
    NSPoint origin = [self bounds].origin;
    int i, count = [[self _arrangedList] count];

    if (size.width < 1)
        size.width = 1;
    if (size.height < 1)
        size.height = 1;
    if (oldSize.width < 1)
        oldSize.width = 1;
    if (oldSize.height < 1)
        oldSize.height = 1;

    if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector(splitView:
                                               resizeSubviewsWithOldSize:)]) {
        [NS_EXTRA(NSSplitView, self)->_delegate splitView: self resizeSubviewsWithOldSize: oldSize];
    } else {

        // Apple docs say just call adjustSubviews
        [self adjustSubviews];
    }
}

- (NSRect) dividerRectAtIndex: (unsigned) index {
    NSRect rect = [[[self _arrangedList] objectAtIndex: index] frame];

    if ([self isVertical]) {
        rect.origin.x = rect.origin.x + rect.size.width;
        rect.size.width = [self dividerThickness];
    } else {
        rect.origin.y = rect.origin.y + rect.size.height;
        rect.size.height = [self dividerThickness];
    }

    return rect;
}

- (void) drawRect: (NSRect) rect {
    int i, count = [[self _arrangedList] count];

    for (i = 0; i < count - 1; i++) {
        if ([self dividerThickness] > 0)
            [self drawDividerInRect: [self dividerRectAtIndex: i]];
    }
}

// Where the mouse grabs a divider: the drawn rectangle, or what the delegate makes of it
- (NSRect) _effectiveRectOfDividerAtIndex: (NSUInteger) index {
    id delegate = NS_EXTRA(NSSplitView, self)->_delegate;
    NSRect drawn = [self dividerRectAtIndex: index];

    if ([delegate respondsToSelector: @selector(splitView:effectiveRect:forDrawnRect:ofDividerAtIndex:)])
        return [delegate splitView: self effectiveRect: drawn forDrawnRect: drawn ofDividerAtIndex: index];
    return drawn;
}

// A delegate may add a second place to grab the divider, such as a handle in a subview
- (NSRect) _additionalEffectiveRectOfDividerAtIndex: (NSUInteger) index {
    id delegate = NS_EXTRA(NSSplitView, self)->_delegate;

    if ([delegate respondsToSelector: @selector(splitView:additionalEffectiveRectOfDividerAtIndex:)])
        return [delegate splitView: self additionalEffectiveRectOfDividerAtIndex: index];
    return NSZeroRect;
}

- (NSUInteger) dividerIndexAtPoint: (NSPoint) point {
    int i, count = [[self _arrangedList] count];

    for (i = 0; i < count - 1; i++) {
        if (NSMouseInRect(point, [self _effectiveRectOfDividerAtIndex: i], [self isFlipped]))
            return i;

        NSRect additional = [self _additionalEffectiveRectOfDividerAtIndex: i];

        if (!NSIsEmptyRect(additional) && NSMouseInRect(point, additional, [self isFlipped]))
            return i;
    }

    return NSNotFound;
}

static CGFloat constrainTo(CGFloat value, CGFloat min, CGFloat max) {
    if (value < min)
        value = min;
    if (value > max)
        value = max;
    return value;
}

- (void) mouseDown: (NSEvent *) event {

    NSPoint firstPoint = [self convertPoint: [event locationInWindow]
                                   fromView: nil];
    NSUInteger divider = [self dividerIndexAtPoint: firstPoint];

    if (divider == NSNotFound) {
        return;
    }

    NSEventType eventType;

    [self _postNoteWillResize];

    do {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSPoint point;

        event = [[self window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                      NSLeftMouseDraggedMask];
        eventType = [event type];

        point = [self convertPoint: [event locationInWindow] fromView: nil];

        if ([self isVertical]) {
            [self setPosition: point.x ofDividerAtIndex: divider];
        } else {
            [self setPosition: point.y ofDividerAtIndex: divider];
        }

        [pool release];
    } while (eventType != NSLeftMouseUp);

    if ([self dividerThickness] > 0)
        [[self window] invalidateCursorRectsForView: self];

    [self _postNoteDidResize];
}

- (void) resetCursorRects {

    if ([self dividerThickness] <= 0)
        return;

    int i, count = [[self _arrangedList] count];
    NSCursor *cursor;

    if ([self isVertical])
        cursor = [NSCursor resizeLeftRightCursor];
    else
        cursor = [NSCursor resizeUpDownCursor];

    for (i = 0; i < count - 1; i++) {
        NSRect rect = [self _effectiveRectOfDividerAtIndex: i];
        NSRect additional = [self _additionalEffectiveRectOfDividerAtIndex: i];

        if (!NSIsEmptyRect(additional))
            [self addCursorRect: additional cursor: cursor];

        // FIX
        // The cursor is activated one pixel past NSMaxY(rect) if we don't do
        // this, not sure where the problem is.
        rect.origin.y -= 1.;

        [self addCursorRect: rect cursor: cursor];
    }
}

// QUIRK: a divider index past the last divider gives a position instead of
// raising: a subview missing on either side counts as the split view's own edge.
// Not documented. Evidence: inference (tier 5): applications that work on macOS
// ask a split view left with one subview for divider 0's range and divide by it.
// Test: tests/appkit-split-view-divider-range.m (test_quirk_missing_divider)
static NSRect arrangedFrameOrEdge(NSSplitView *splitView, NSArray *arranged, NSInteger index, BOOL leading) {
    if (index < (NSInteger) [arranged count])
        return [[arranged objectAtIndex: index] frame];

    NSRect bounds = [splitView bounds];
    if ([splitView isVertical])
        return NSMakeRect(leading ? NSMinX(bounds) : NSMaxX(bounds), NSMinY(bounds), 0, NSHeight(bounds));
    return NSMakeRect(NSMinX(bounds), leading ? NSMinY(bounds) : NSMaxY(bounds), NSWidth(bounds), 0);
}

// The divider can move until the subview before it is empty (minimum) or the
// subview after it is, leaving only the divider (maximum); a delegate may
// narrow that range.
- (CGFloat) minPossiblePositionOfDividerAtIndex: (int) index {
    NSArray *arranged = [self _arrangedList];

    NSAssert(index >= 0, @"divider index out of range");

    NSRect frame = arrangedFrameOrEdge(self, arranged, index, YES);
    CGFloat min = [self isVertical] ? NSMinX(frame) : NSMinY(frame);

    if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector
                   (splitView:constrainMinCoordinate:ofSubviewAt:)])
        min = [NS_EXTRA(NSSplitView, self)->_delegate splitView: self
                    constrainMinCoordinate: min
                               ofSubviewAt: index];
    return min;
}

- (CGFloat) maxPossiblePositionOfDividerAtIndex: (int) index {
    NSArray *arranged = [self _arrangedList];

    NSAssert(index >= 0, @"divider index out of range");

    NSRect frame = arrangedFrameOrEdge(self, arranged, index + 1, NO);
    CGFloat max = ([self isVertical] ? NSMaxX(frame) : NSMaxY(frame)) - [self dividerThickness];

    if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector
                   (splitView:constrainMaxCoordinate:ofSubviewAt:)])
        max = [NS_EXTRA(NSSplitView, self)->_delegate splitView: self
                    constrainMaxCoordinate: max
                               ofSubviewAt: index];
    return max;
}

/** adjusts the subviews on either side of the divider while
 * honoring the constraints imposed by the delegate (if any)
 */
- (void) setPosition: (CGFloat) position ofDividerAtIndex: (int) index {
    [self setNeedsUpdateConstraints: YES];
    NSAssert(index >= 0 && index < [[self _arrangedList] count] - 1,
             @"divider index out of range");

    NSView *subview0 = [[self _arrangedList] objectAtIndex: index];
    NSView *subview1 = [[self _arrangedList] objectAtIndex: index + 1];

    BOOL subview0Expanded = [self isSubviewCollapsed: subview0] == NO;
    BOOL subview1Expanded = [self isSubviewCollapsed: subview1] == NO;

    CGFloat minPosition = 0;
    CGFloat maxPosition = 0;

    NSRect frame0 = NSZeroRect;
    NSRect frame1 = NSZeroRect;

    if (subview0Expanded) {
        frame0 = [subview0 frame];
    }

    if (subview1Expanded) {
        frame1 = [subview1 frame];
    }

    // Determine the minimum position
    if (subview0Expanded) {
        if ([self isVertical]) {
            minPosition = NSMinX(frame0);
        } else {
            minPosition = NSMinY(frame0);
        }
    } else {
        NSAssert(subview1Expanded, @"both are collapsed??");
        if ([self isVertical]) {
            minPosition = NSMinX(frame1);
        } else {
            minPosition = NSMinY(frame1);
        }
    }

    // Determine the maximum position
    if (subview1Expanded) {
        if ([self isVertical]) {
            maxPosition = NSMaxX(frame1);
        } else {
            maxPosition = NSMaxY(frame1);
        }
    } else {
        NSAssert(subview0Expanded, @"both are collapsed??");
        if ([self isVertical]) {
            maxPosition = NSMaxX(frame0);
        } else {
            maxPosition = NSMaxY(frame0);
        }
    }

    // Check in with the delegate and see if it wants to tweak the min and max

    if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector
                   (splitView:constrainMinCoordinate:ofSubviewAt:)] ||
        [NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector
                   (splitView:constrainMaxCoordinate:ofSubviewAt:)]) {
        // Use the modern API
        if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector
                       (splitView:constrainMinCoordinate:ofSubviewAt:)]) {
            minPosition = [NS_EXTRA(NSSplitView, self)->_delegate splitView: self
                        constrainMinCoordinate: minPosition
                                   ofSubviewAt: index];
        }
        if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector
                       (splitView:constrainMaxCoordinate:ofSubviewAt:)]) {
            maxPosition = [NS_EXTRA(NSSplitView, self)->_delegate splitView: self
                        constrainMaxCoordinate: maxPosition
                                   ofSubviewAt: index];
        }
    } else if ([NS_EXTRA(NSSplitView, self)->_delegate respondsToSelector: @selector
                          (splitView:
                                  constrainMinCoordinate:maxCoordinate
                                                        :ofSubviewAt:)]) {
        // Use the deprecated API

        [NS_EXTRA(NSSplitView, self)->_delegate splitView: self
                constrainMinCoordinate: &minPosition
                         maxCoordinate: &maxPosition
                           ofSubviewAt: index];
    }

    // And if it wants to constrain the divider position
    BOOL delegateWantsTrackConstraining = [NS_EXTRA(NSSplitView, self)->_delegate
            respondsToSelector: @selector(splitView:
                                        constrainSplitPosition:ofSubviewAt:)];

    if (delegateWantsTrackConstraining) {
        position = [NS_EXTRA(NSSplitView, self)->_delegate splitView: self
                 constrainSplitPosition: position
                            ofSubviewAt: index];
    }

    // OK we're ready to figure out where the divider can be positioned
    NSRect resize0 = frame0;
    NSRect resize1 = frame1;

    BOOL subviewsWereCollapsedOrExpanded = NO;
    BOOL checkWithDelegateAboutCollapsingViews = [NS_EXTRA(NSSplitView, self)->_delegate
            respondsToSelector: @selector(splitView:canCollapseSubview:)];
    if ([self isVertical]) {

        CGFloat lastPosition = NSMaxX(resize0);

        CGFloat delta = floor(position - lastPosition);

        resize0.size.width += delta;

        resize1.size.width -= delta;

        if (checkWithDelegateAboutCollapsingViews) {
            if (position < minPosition) {
                if ([NS_EXTRA(NSSplitView, self)->_delegate splitView: self canCollapseSubview: subview0]) {
                    [subview0 setHidden: YES];
                    subviewsWereCollapsedOrExpanded = YES;
                }
            } else if (position > maxPosition) {
                if ([NS_EXTRA(NSSplitView, self)->_delegate splitView: self canCollapseSubview: subview1]) {
                    [subview1 setHidden: YES];
                    subviewsWereCollapsedOrExpanded = YES;
                }
            }
        }

        // But make sure collapsed views can reappear
        if (position > minPosition && [subview0 isHidden]) {
            [subview0 setHidden: NO];
            subviewsWereCollapsedOrExpanded = YES;
        } else if (position < maxPosition && [subview1 isHidden]) {
            [subview1 setHidden: NO];
            subviewsWereCollapsedOrExpanded = YES;
        }

        // Figure out the adjusted widths
        resize0.size.width =
                constrainTo(NSWidth(resize0), minPosition, maxPosition);
        resize1.size.width =
                constrainTo(NSWidth(resize1), minPosition, maxPosition);
        resize1.origin.x =
                (NSMinX(frame1) + NSWidth(frame1)) - NSWidth(resize1);
    } else {

        CGFloat lastPosition = NSMaxY(resize0);
        CGFloat delta = floor(position - lastPosition);

        resize0.size.height += delta;

        resize1.size.height -= delta;

        if (checkWithDelegateAboutCollapsingViews) {
            if (position < minPosition) {
                if ([NS_EXTRA(NSSplitView, self)->_delegate splitView: self canCollapseSubview: subview0]) {
                    [subview0 setHidden: YES];
                    subviewsWereCollapsedOrExpanded = YES;
                }
            } else if (position > maxPosition) {
                if ([NS_EXTRA(NSSplitView, self)->_delegate splitView: self canCollapseSubview: subview1]) {
                    [subview1 setHidden: YES];
                    subviewsWereCollapsedOrExpanded = YES;
                }
            }
        }

        // But make sure collapsed views can reappear
        if (position > minPosition && [subview0 isHidden]) {
            [subview0 setHidden: NO];
            subviewsWereCollapsedOrExpanded = YES;
        } else if (position < maxPosition && [subview1 isHidden]) {
            [subview1 setHidden: NO];
            subviewsWereCollapsedOrExpanded = YES;
        }

        // Figure out the adjusted heights
        resize0.size.height =
                constrainTo(NSHeight(resize0), minPosition, maxPosition);
        resize1.size.height =
                constrainTo(NSHeight(resize1), minPosition, maxPosition);
        resize1.origin.y =
                (NSMinY(frame1) + NSHeight(frame1)) - NSHeight(resize1);
    }

    if (subviewsWereCollapsedOrExpanded) {
        // It doesn't really matter what happened with the divider because we
        // need to get the views re-laid out - so fall back to adjustSubviews
        // and bail
        [self adjustSubviews];
        return;
    }

    // Nothing special happened so just resize the subviews as expected
    if ([subview0 isHidden] == NO) {
        [subview0 setFrame: resize0];
        // Tell the view to redisplay otherwise there are drawing artifacts
        [subview0 setNeedsDisplay: YES];
    }

    if ([subview1 isHidden] == NO) {
        [subview1 setFrame: resize1];
        // Tell the view to redisplay otherwise there are drawing artifacts
        [subview1 setNeedsDisplay: YES];
    }

    [self _recordPreferredLengths];
    [self setNeedsDisplay: YES];
    [self _autosaveSubviewLayoutIfNecessary];
}

@end

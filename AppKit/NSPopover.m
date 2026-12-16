/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import <AppKit/NSApplication.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSEvent.h>
#import "NSDelegateNotifications.h"
#import <AppKit/NSPanel.h>
#import <AppKit/NSPopover.h>
#import <AppKit/NSView.h>
#import <AppKit/NSViewController.h>

NSNotificationName const NSPopoverDidCloseNotification = @"NSPopoverDidCloseNotification";
NSNotificationName const NSPopoverWillCloseNotification = @"NSPopoverWillCloseNotification";
NSNotificationName const NSPopoverWillShowNotification = @"NSPopoverWillShowNotification";
NSNotificationName const NSPopoverDidShowNotification = @"NSPopoverDidShowNotification";

// The edge of a popover's panel, drawn above its content so it stays visible however the content draws.
// It has a layer so it also composites above layer-backed views in the panel's frame.
// Inference: popovers are shown with a visible edge against the window beneath, and the content view
// fills the borderless panel, leaving nowhere else to draw it.
@interface _NSPopoverOutlineView : NSView
@end

@implementation _NSPopoverOutlineView

- (void) drawRect: (NSRect) rect {
    [[NSColor separatorColor] setFill];
    NSFrameRectWithWidthUsingOperation([self bounds], 1, NSCompositeSourceOver);
}

- (NSView *) hitTest: (NSPoint) point {
    return nil;
}

@end

static void outlinePanel(NSPanel *panel) {
    NSView *frame = [[panel contentView] superview];

    for (NSView *view in [[[frame subviews] copy] autorelease])
        if ([view isKindOfClass: [_NSPopoverOutlineView class]])
            [view removeFromSuperview];

    NSView *outline = [[_NSPopoverOutlineView alloc] initWithFrame: [frame bounds]];
    [outline setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [outline setWantsLayer: YES];
    [frame addSubview: outline];
    [outline release];
}

@implementation NSPopover

@synthesize behavior = _behavior;
@synthesize animates = _animates;
@synthesize contentSize = _contentSize;
@synthesize contentViewController = _contentViewController;
@synthesize positioningRect = _positioningRect;

- (instancetype) init {
    if ((self = [super init]))
        _animates = YES;
    return self;
}

// Keyed-archive names as GNUstep's NSPopover (LGPL, libs-gui) reads them.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ only decodes keyed archives", [self class]];
    if ((self = [super initWithCoder: coder])) {
        _behavior = [coder decodeIntegerForKey: @"NSBehavior"];
        _animates = [coder decodeBoolForKey: @"NSAnimates"];
        _contentSize = NSMakeSize([coder decodeDoubleForKey: @"NSContentWidth"],
                                  [coder decodeDoubleForKey: @"NSContentHeight"]);
        _contentViewController = [[coder decodeObjectForKey: @"NSContentViewController"] retain];
    }
    return self;
}

- (id<NSPopoverDelegate>) delegate {
    return _delegate;
}

// The delegate is an observer of the popover's notifications for the methods it implements.
- (void) setDelegate: (id<NSPopoverDelegate>) delegate {
    NSDelegateNotification notes[] = {{NSPopoverWillShowNotification, @selector(popoverWillShow:)},
                                      {NSPopoverDidShowNotification, @selector(popoverDidShow:)},
                                      {NSPopoverWillCloseNotification, @selector(popoverWillClose:)},
                                      {NSPopoverDidCloseNotification, @selector(popoverDidClose:)},
                                      {nil, NULL}};

    NSDelegateNotificationsRemove(_delegate, self, notes);
    _delegate = delegate;
    NSDelegateNotificationsAdd(_delegate, self, notes);
}

- (void) dealloc {
    [self _stopClosingAutomatically];
    [self setDelegate: nil];
    [_panel orderOut: nil];
    [_panel release];
    [_appearance release];
    [_contentViewController release];
    [super dealloc];
}

- (NSAppearance *) appearance {
    return _appearance;
}

- (void) setAppearance: (NSAppearance *) appearance {
    [self willChangeValueForKey: @"effectiveAppearance"];
    [appearance retain];
    [_appearance release];
    _appearance = appearance;
    [self didChangeValueForKey: @"effectiveAppearance"];
    [_panel setAppearance: [self effectiveAppearance]];
}

// Private API: asks that the content be drawn with the popover's appearance. The content is
// always given the popover's effective appearance here (see -showRelativeToRect:...), so there
// is nothing to change.
- (void) _setRequiresCorrectContentAppearance: (BOOL) flag {
}

- (NSAppearance *) effectiveAppearance {
    if (_appearance != nil)
        return _appearance;
    // QUIRK: without an appearance of its own, a popover's effective
    // appearance is NSAppearanceNameVibrantLight or NSAppearanceNameVibrantDark,
    // whichever matches the application's effective appearance, not the
    // application's appearance itself. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2). Test: tests/appkit-popover-appearance.m
    NSAppearanceName name = [[NSApp effectiveAppearance]
            bestMatchFromAppearancesWithNames: @[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
    return [NSAppearance appearanceNamed: [name isEqualToString: NSAppearanceNameDarkAqua]
                                                  ? NSAppearanceNameVibrantDark
                                                  : NSAppearanceNameVibrantLight];
}

- (BOOL) isShown {
    return [_panel isVisible];
}

- (void) _notify: (NSNotificationName) name delegateSelector: (SEL) selector {
    [[NSNotificationCenter defaultCenter] postNotificationName: name object: self];
}

- (void) showRelativeToRect: (NSRect) positioningRect
                     ofView: (NSView *) positioningView
              preferredEdge: (NSRectEdge) preferredEdge
{
    NSWindow *window = [positioningView window];
    if (window == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"NSPopover positioning view %@ is not in a window", positioningView];
    if (_contentViewController == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"NSPopover %@ has no content view controller", self];

    NSView *content = [_contentViewController view];
    NSSize size = NSEqualSizes(_contentSize, NSZeroSize) ? [content frame].size : _contentSize;
    if (NSIsEmptyRect(positioningRect))
        positioningRect = [positioningView bounds];
    _positioningRect = positioningRect;

    // The edge is given in the positioning view's coordinates; screen coordinates are never flipped.
    if ([positioningView isFlipped] && (preferredEdge == NSMinYEdge || preferredEdge == NSMaxYEdge))
        preferredEdge = preferredEdge == NSMinYEdge ? NSMaxYEdge : NSMinYEdge;
    NSRect anchor = [window convertRectToScreen: [positioningView convertRect: positioningRect toView: nil]];
    NSPoint origin;
    switch (preferredEdge) {
    case NSMinXEdge:
        origin = NSMakePoint(NSMinX(anchor) - size.width, NSMidY(anchor) - size.height / 2);
        break;
    case NSMaxXEdge:
        origin = NSMakePoint(NSMaxX(anchor), NSMidY(anchor) - size.height / 2);
        break;
    case NSMinYEdge:
        origin = NSMakePoint(NSMidX(anchor) - size.width / 2, NSMinY(anchor) - size.height);
        break;
    default:
        origin = NSMakePoint(NSMidX(anchor) - size.width / 2, NSMaxY(anchor));
        break;
    }

    if (_panel == nil) {
        _panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
                                            styleMask: NSWindowStyleMaskBorderless
                                              backing: NSBackingStoreBuffered
                                                defer: NO];
        [_panel setReleasedWhenClosed: NO];
        [_panel setLevel: NSPopUpMenuWindowLevel];
    }
    [_panel setAppearance: [self effectiveAppearance]];
    [_panel setContentView: content];
    [_panel setFrame: NSMakeRect(origin.x, origin.y, size.width, size.height) display: NO];
    outlinePanel(_panel);

    [self _notify: NSPopoverWillShowNotification delegateSelector: @selector(popoverWillShow:)];
    [_panel orderFront: nil];
    [self _closeAutomaticallyFromWindow: window];
    [self _notify: NSPopoverDidShowNotification delegateSelector: @selector(popoverDidShow:)];
}

// Whether a click in WINDOW is inside the popover: in its panel or a window attached to it. Interacting with a panel
// that becomes key only when needed does not close a transient popover either
// (https://developer.apple.com/documentation/appkit/nspopover/behavior-swift.enum/transient).
- (BOOL) _isInsideWindow: (NSWindow *) window {
    for (NSWindow *ancestor = window; ancestor != nil; ancestor = [ancestor parentWindow])
        if (ancestor == _panel)
            return YES;
    return [window isKindOfClass: [NSPanel class]] && [(NSPanel *) window becomesKeyOnlyIfNeeded];
}

// A transient popover closes when the user clicks outside it, a semitransient one when the user clicks in the window
// of its positioning view (https://developer.apple.com/documentation/appkit/nspopover/behavior-swift.enum). Both
// consult the delegate. Every popover closes with the window of its positioning view
// (https://developer.apple.com/documentation/appkit/nspopover/behavior-swift.enum/applicationdefined).
- (void) _closeAutomaticallyFromWindow: (NSWindow *) window {
    [self _stopClosingAutomatically];
    _positioningWindow = window;
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(_positioningWindowWillClose:)
                                                 name: NSWindowWillCloseNotification
                                               object: window];
    if (_behavior != NSPopoverBehaviorTransient && _behavior != NSPopoverBehaviorSemitransient)
        return;

    // Not retained by the handler: the monitor is removed before the popover goes away.
    __block NSPopover *popover = self;
    NSEventMask closing = NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown |
                          NSEventMaskKeyDown;
    _closeMonitor = [[NSEvent addLocalMonitorForEventsMatchingMask: closing handler: ^NSEvent *(NSEvent *event) {
        if ([event type] == NSEventTypeKeyDown)
            return [popover _closeForEscape: event] ? nil : event;
        [popover _closeForClick: event];
        return event;
    }] retain];
}

// QUIRK: a shown transient or semitransient popover closes (through -performClose:) on a plain Escape typed in its
// own window or in the window of its positioning view, and the key goes no further. Not documented. Evidence:
// inference only (tier 5): the behavior enum closes these popovers on user interaction, and NSPopover conforms to
// NSStandardKeyBindingResponding, whose cancelOperation: is Escape. The one forum report
// (developer.apple.com/forums/thread/704166, Escape with VoiceOver closing the positioning window) handles Escape
// in its own content view and does not settle it. Our popover window does not become key, so the key arrives at
// the positioning view's window and is taken here. Application-defined popovers are left to the application.
// Test: tests/appkit-popover-behavior.m "Escape closes a transient popover" (quirk).
- (BOOL) _closeForEscape: (NSEvent *) event {
    if (![[event charactersIgnoringModifiers] isEqualToString: @"\033"] ||
        ([event modifierFlags] & NSDeviceIndependentModifierFlagsMask) != 0)
        return NO;
    NSWindow *window = [event window];
    if (window != _positioningWindow && window != _panel)
        return NO;
    [self performClose: self];
    return YES;
}

- (void) _closeForClick: (NSEvent *) event {
    NSWindow *window = [event window];
    BOOL closes = _behavior == NSPopoverBehaviorTransient ? ![self _isInsideWindow: window] : window == _positioningWindow;
    if (closes)
        [self performClose: self];
}

- (void) _positioningWindowWillClose: (NSNotification *) note {
    [self close];
}

- (void) _stopClosingAutomatically {
    if (_closeMonitor != nil) {
        [NSEvent removeMonitor: _closeMonitor];
        [_closeMonitor release];
        _closeMonitor = nil;
    }
    if (_positioningWindow != nil) {
        [[NSNotificationCenter defaultCenter] removeObserver: self name: NSWindowWillCloseNotification
                                                      object: _positioningWindow];
        _positioningWindow = nil;
    }
}

- (void) performClose: (id) sender {
    if ([_delegate respondsToSelector: @selector(popoverShouldClose:)] &&
        ![_delegate popoverShouldClose: self])
        return;
    [self close];
}

- (void) close {
    if (![self isShown])
        return;
    [self _notify: NSPopoverWillCloseNotification delegateSelector: @selector(popoverWillClose:)];
    [self _stopClosingAutomatically];
    [_panel orderOut: nil];
    [self _notify: NSPopoverDidCloseNotification delegateSelector: @selector(popoverDidClose:)];
}

@end

NSString * const NSPopoverCloseReasonKey = @"NSPopoverCloseReasonKey";

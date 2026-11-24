/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

#import "NSGestureRecognizer-Private.h"
#import <AppKit/NSClickGestureRecognizer.h>

#import <AppKit/NSEvent.h>
#import <AppKit/NSView.h>

// The state lives in the legacy-ABI extras.
#define CLICK NS_EXTRA(NSClickGestureRecognizer, self)

@implementation NSClickGestureRecognizer

+ (unsigned int) _defaultDelayedEvents {
    return _NSGestureRecognizerDelaysPrimaryMouseButtonEvents;
}

- (void)dealloc {
    NS_EXTRA_FREE(NSClickGestureRecognizer, self);
    [super dealloc];
}
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super initWithTarget:target action:action])) {
        CLICK->_requiredClicks = 1;
        CLICK->_requiredTouches = 1;
        CLICK->_buttonMask = 1;
    }
    return self;
}
- (NSInteger)numberOfClicksRequired { return CLICK->_requiredClicks; }
- (void)setNumberOfClicksRequired:(NSInteger)value { CLICK->_requiredClicks = value; CLICK->_trackingClick = NO; }
- (NSInteger)numberOfTouchesRequired { return CLICK->_requiredTouches; }
- (void)setNumberOfTouchesRequired:(NSInteger)value { CLICK->_requiredTouches = value; CLICK->_trackingClick = NO; }
- (NSUInteger)buttonMask { return CLICK->_buttonMask; }
- (void)setButtonMask:(NSUInteger)value { CLICK->_buttonMask = value; CLICK->_trackingClick = NO; }
- (BOOL)_isTrackingClick { return CLICK->_trackingClick; }
- (void)_resetRecognition { if (!CLICK->_trackingClick) [self setState:NSGestureRecognizerStatePossible]; }
- (void)_beginClick:(NSEvent *)event {
    CLICK->_trackingClick = NO;
    [self setState:NSGestureRecognizerStatePossible];
    NSInteger button = [event buttonNumber];
    if (![self isEnabled] || CLICK->_requiredClicks <= 0 || CLICK->_requiredTouches != 1 ||
        button < 0 || button >= sizeof(NSUInteger) * 8 || !(CLICK->_buttonMask & ((NSUInteger)1 << button)))
        return;
    id delegate = [self delegate];
    if ([delegate respondsToSelector:@selector(gestureRecognizer:shouldAttemptToRecognizeWithEvent:)] &&
        ![delegate gestureRecognizer:self shouldAttemptToRecognizeWithEvent:event])
        return;
    CLICK->_trackingClick = YES;
    CLICK->_trackingCount = [event clickCount];
    CLICK->_trackingButton = button;
    CLICK->_trackingPoint = [event locationInWindow];
}
- (void)_endClick:(NSEvent *)event {
    BOOL tracking = CLICK->_trackingClick;
    CLICK->_trackingClick = NO;
    NSView *view = [self view];
    NSPoint point = [event locationInWindow];
    NSPoint local = [view convertPoint:point fromView:nil];
    CGFloat dx = point.x - CLICK->_trackingPoint.x, dy = point.y - CLICK->_trackingPoint.y;
    if (tracking && [self isEnabled] && view != nil && CLICK->_requiredClicks > 0 &&
        [event buttonNumber] == CLICK->_trackingButton &&
        CLICK->_trackingCount > 0 && CLICK->_trackingCount % CLICK->_requiredClicks == 0 &&
        [view hitTest:[[view superview] convertPoint:point fromView:nil]] != nil &&
        NSPointInRect(local, [view bounds]) && dx * dx + dy * dy <= 100) {
        id delegate = [self delegate];
        if ([delegate respondsToSelector:@selector(gestureRecognizerShouldBegin:)] &&
            ![delegate gestureRecognizerShouldBegin:self]) {
            [self setState:NSGestureRecognizerStateFailed];
        } else {
            [self setState:NSGestureRecognizerStateRecognized];
        }
        [self performSelector:@selector(_resetRecognition) withObject:nil afterDelay:0];
    } else {
        [self setState:NSGestureRecognizerStateFailed];
        [self performSelector:@selector(_resetRecognition) withObject:nil afterDelay:0];
    }
}
- (void)_dragClick:(NSEvent *)event {
    NSPoint point = [event locationInWindow];
    CGFloat dx = point.x - CLICK->_trackingPoint.x, dy = point.y - CLICK->_trackingPoint.y;
    if (dx * dx + dy * dy > 100)
        CLICK->_trackingClick = NO;
}
- (void)mouseDragged:(NSEvent *)event { [self _dragClick:event]; }
- (void)rightMouseDragged:(NSEvent *)event { [self _dragClick:event]; }
- (void)otherMouseDragged:(NSEvent *)event { [self _dragClick:event]; }
- (void)mouseDown:(NSEvent *)event { [self _beginClick:event]; }
- (void)mouseUp:(NSEvent *)event { [self _endClick:event]; }
- (void)rightMouseDown:(NSEvent *)event { [self _beginClick:event]; }
- (void)rightMouseUp:(NSEvent *)event { [self _endClick:event]; }
- (void)otherMouseDown:(NSEvent *)event { [self _beginClick:event]; }
- (void)otherMouseUp:(NSEvent *)event { [self _endClick:event]; }
@end

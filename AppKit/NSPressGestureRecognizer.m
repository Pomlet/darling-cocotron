/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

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
#import <AppKit/NSPressGestureRecognizer.h>

#import <AppKit/NSEvent.h>

// The state lives in the legacy-ABI extras.
#define PRESS NS_EXTRA(NSPressGestureRecognizer, self)

@implementation NSPressGestureRecognizer

+ (unsigned int) _defaultDelayedEvents {
    return _NSGestureRecognizerDelaysPrimaryMouseButtonEvents;
}

- (void)dealloc {
    NS_EXTRA_FREE(NSPressGestureRecognizer, self);
    [super dealloc];
}

// The documentation gives the double-click interval and distance as the
// defaults; AppKit has no public double-click distance, so this uses the
// 10-point click slop NSClickGestureRecognizer uses.
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super initWithTarget:target action:action])) {
        PRESS->_minimumPressDuration = [NSEvent doubleClickInterval];
        PRESS->_allowableMovement = 10;
        PRESS->_buttonMask = 1;
        PRESS->_requiredTouches = 1;
    }
    return self;
}

- (NSTimeInterval)minimumPressDuration { return PRESS->_minimumPressDuration; }
- (void)setMinimumPressDuration:(NSTimeInterval)value { PRESS->_minimumPressDuration = value; }
- (CGFloat)allowableMovement { return PRESS->_allowableMovement; }
- (void)setAllowableMovement:(CGFloat)value { PRESS->_allowableMovement = value; }
- (NSUInteger)buttonMask { return PRESS->_buttonMask; }
- (void)setButtonMask:(NSUInteger)value { PRESS->_buttonMask = value; PRESS->_tracking = NO; }
- (NSInteger)numberOfTouchesRequired { return PRESS->_requiredTouches; }
- (void)setNumberOfTouchesRequired:(NSInteger)value { PRESS->_requiredTouches = value; PRESS->_tracking = NO; }

- (void)_fail {
    PRESS->_tracking = NO;
    [self setState:NSGestureRecognizerStateFailed];
}

- (void)_pressDown:(NSEvent *)event {
    NSInteger button = [event buttonNumber];
    if (PRESS->_tracking || ![self isEnabled] || PRESS->_requiredTouches != 1 ||
        button < 0 || button >= sizeof(NSUInteger) * 8 || !(PRESS->_buttonMask & ((NSUInteger)1 << button)))
        return;

    PRESS->_tracking = YES;
    PRESS->_trackingButton = button;
    PRESS->_trackingPoint = [event locationInWindow];
    PRESS->_trackingTime = [event timestamp];
}

// Moving further than allowableMovement along either axis fails the press.
- (void)_pressDragged:(NSEvent *)event {
    if (!PRESS->_tracking || [event buttonNumber] != PRESS->_trackingButton)
        return;

    NSPoint point = [event locationInWindow];
    if (fabs(point.x - PRESS->_trackingPoint.x) > PRESS->_allowableMovement ||
        fabs(point.y - PRESS->_trackingPoint.y) > PRESS->_allowableMovement)
        [self _fail];
}

// Releasing the button after holding it for minimumPressDuration recognizes
// the press; releasing it sooner fails it.
- (void)_pressUp:(NSEvent *)event {
    if (!PRESS->_tracking || [event buttonNumber] != PRESS->_trackingButton)
        return;

    [self _pressDragged:event];
    if (!PRESS->_tracking)
        return;

    PRESS->_tracking = NO;
    BOOL held = [event timestamp] - PRESS->_trackingTime >= PRESS->_minimumPressDuration;
    [self setState:held ? NSGestureRecognizerStateRecognized : NSGestureRecognizerStateFailed];
}

- (void)mouseDown:(NSEvent *)event { [self _pressDown:event]; }
- (void)rightMouseDown:(NSEvent *)event { [self _pressDown:event]; }
- (void)otherMouseDown:(NSEvent *)event { [self _pressDown:event]; }
- (void)mouseDragged:(NSEvent *)event { [self _pressDragged:event]; }
- (void)rightMouseDragged:(NSEvent *)event { [self _pressDragged:event]; }
- (void)otherMouseDragged:(NSEvent *)event { [self _pressDragged:event]; }
- (void)mouseUp:(NSEvent *)event { [self _pressUp:event]; }
- (void)rightMouseUp:(NSEvent *)event { [self _pressUp:event]; }
- (void)otherMouseUp:(NSEvent *)event { [self _pressUp:event]; }

- (void)reset {
    PRESS->_tracking = NO;
    [super reset];
}

@end

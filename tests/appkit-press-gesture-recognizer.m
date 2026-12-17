/*
 * NSPressGestureRecognizer, fed mouse events directly, per its documented
 * contract:
 *  - the defaults (primary button, one touch, the double-click interval);
 *  - holding the button for minimumPressDuration and releasing it recognizes
 *    the press, releasing it sooner fails it;
 *  - moving further than allowableMovement along either axis fails it;
 *  - a button outside buttonMask is ignored.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static NSEvent *mouse(NSEventType type, NSPoint point, NSTimeInterval time)
{
    return [NSEvent mouseEventWithType: type location: point modifierFlags: 0 timestamp: time
                          windowNumber: 0 context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

// A recognizer for 0.5 s presses moving at most 5 points.
static NSPressGestureRecognizer *recognizer(void)
{
    NSPressGestureRecognizer *r = [[[NSPressGestureRecognizer alloc] initWithTarget: nil action: NULL] autorelease];
    r.minimumPressDuration = 0.5;
    r.allowableMovement = 5;
    return r;
}

static NSGestureRecognizerState press(NSPoint up, NSTimeInterval held)
{
    NSPressGestureRecognizer *r = recognizer();
    [r mouseDown: mouse(NSEventTypeLeftMouseDown, NSMakePoint(50, 50), 100)];
    [r mouseUp: mouse(NSEventTypeLeftMouseUp, up, 100 + held)];
    return r.state;
}

int main(void)
{
    @autoreleasepool {
        NSPressGestureRecognizer *r = [[NSPressGestureRecognizer alloc] initWithTarget: nil action: NULL];
        expect(r.buttonMask == 1, "buttonMask defaults to the primary button");
        expect(r.numberOfTouchesRequired == 1, "numberOfTouchesRequired defaults to 1");
        expect(r.minimumPressDuration == [NSEvent doubleClickInterval], "minimumPressDuration defaults to the double-click interval");
        expect(r.allowableMovement > 0, "allowableMovement is positive");
        expect(r.delaysPrimaryMouseButtonEvents, "primary button events are delayed");

        r.numberOfTouchesRequired = 2;
        expect(r.numberOfTouchesRequired == 2, "numberOfTouchesRequired is settable");
        [r release];

        expect(press(NSMakePoint(50, 50), 0.6) == NSGestureRecognizerStateRecognized, "a long press is recognized");
        expect(press(NSMakePoint(50, 50), 0.2) == NSGestureRecognizerStateFailed, "a short press fails");
        expect(press(NSMakePoint(54, 46), 0.6) == NSGestureRecognizerStateRecognized, "movement within allowableMovement");
        expect(press(NSMakePoint(56, 50), 0.6) == NSGestureRecognizerStateFailed, "movement past allowableMovement on x fails");

        r = recognizer();
        [r mouseDown: mouse(NSEventTypeLeftMouseDown, NSMakePoint(50, 50), 100)];
        [r mouseDragged: mouse(NSEventTypeLeftMouseDragged, NSMakePoint(50, 40), 100.1)];
        expect(r.state == NSGestureRecognizerStateFailed, "dragging past allowableMovement on y fails");

        r = recognizer();
        [r rightMouseDown: mouse(NSEventTypeRightMouseDown, NSMakePoint(50, 50), 100)];
        [r rightMouseUp: mouse(NSEventTypeRightMouseUp, NSMakePoint(50, 50), 101)];
        expect(r.state == NSGestureRecognizerStatePossible, "a button outside buttonMask is ignored");

        r = recognizer();
        r.buttonMask = 2;
        [r rightMouseDown: mouse(NSEventTypeRightMouseDown, NSMakePoint(50, 50), 100)];
        [r rightMouseUp: mouse(NSEventTypeRightMouseUp, NSMakePoint(50, 50), 101)];
        expect(r.state == NSGestureRecognizerStateRecognized, "the secondary button once in buttonMask");
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}

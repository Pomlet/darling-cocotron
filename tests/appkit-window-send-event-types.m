// CFLAGS: -framework Foundation -framework AppKit
//
// -[NSWindow sendEvent:] delivers gesture, pressure, tablet, Quick Look and cursor-update events to the view under the
// event, and NSResponder passes each of them on to the next responder by default
// (https://developer.apple.com/documentation/appkit/nsresponder/tabletpoint(with:), changemode(with:)). A change-mode
// event goes to the first responder. Application- and system-defined events reach the window without effect.
#import <AppKit/AppKit.h>
#include <stdio.h>

// Stands in for events only the system creates (swipe, tablet, Quick Look...), reporting the fields NSWindow reads.
@interface TypedEvent : NSEvent {
    NSEventType _eventType;
    NSPoint _location;
    NSWindow *_eventWindow;
}
@end

@implementation TypedEvent
+ (instancetype) eventOfType: (NSEventType) type at: (NSPoint) location in: (NSWindow *) window {
    TypedEvent *event = [[[self alloc] init] autorelease];
    event->_eventType = type;
    event->_location = location;
    event->_eventWindow = window;
    return event;
}

- (NSEventType) type {
    return _eventType;
}

- (NSPoint) locationInWindow {
    return _location;
}

- (NSWindow *) window {
    return _eventWindow;
}

- (NSInteger) windowNumber {
    return [_eventWindow windowNumber];
}

- (NSEventModifierFlags) modifierFlags {
    return 0;
}
@end

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface Recorder : NSView {
@public
    NSMutableArray *received;
}
@end

@implementation Recorder
- (BOOL) acceptsFirstResponder {
    return YES;
}

- (void) swipeWithEvent: (NSEvent *) event {
    [received addObject: NSStringFromSelector(_cmd)];
}

- (void) smartMagnifyWithEvent: (NSEvent *) event {
    [received addObject: NSStringFromSelector(_cmd)];
}

- (void) beginGestureWithEvent: (NSEvent *) event {
    [received addObject: NSStringFromSelector(_cmd)];
}

- (void) endGestureWithEvent: (NSEvent *) event {
    [received addObject: NSStringFromSelector(_cmd)];
}

- (void) quickLookWithEvent: (NSEvent *) event {
    [received addObject: NSStringFromSelector(_cmd)];
}

- (void) pressureChangeWithEvent: (NSEvent *) event {
    [received addObject: NSStringFromSelector(_cmd)];
}

- (void) tabletPoint: (NSEvent *) event {
    [received addObject: NSStringFromSelector(_cmd)];
}

- (void) tabletProximity: (NSEvent *) event {
    [received addObject: NSStringFromSelector(_cmd)];
}

- (void) cursorUpdate: (NSEvent *) event {
    [received addObject: NSStringFromSelector(_cmd)];
}

- (void) changeModeWithEvent: (NSEvent *) event {
    [received addObject: NSStringFromSelector(_cmd)];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        Recorder *parent = [[[Recorder alloc] initWithFrame: NSMakeRect(100, 0, 100, 100)] autorelease];
        parent->received = [NSMutableArray array];
        NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [parent addSubview: child];
        [[window contentView] addSubview: parent];
        [window orderFront: nil];

        struct {
            NSEventType type;
            NSString *selector;
        } cases[] = {
            { NSEventTypeSwipe, @"swipeWithEvent:" },
            { NSEventTypeSmartMagnify, @"smartMagnifyWithEvent:" },
            { NSEventTypeBeginGesture, @"beginGestureWithEvent:" },
            { NSEventTypeEndGesture, @"endGestureWithEvent:" },
            { NSEventTypeQuickLook, @"quickLookWithEvent:" },
            { NSEventTypePressure, @"pressureChangeWithEvent:" },
            { NSEventTypeTabletPoint, @"tabletPoint:" },
            { NSEventTypeTabletProximity, @"tabletProximity:" },
            { NSEventTypeCursorUpdate, @"cursorUpdate:" },
        };
        for (size_t i = 0; i < sizeof(cases) / sizeof(*cases); i++) {
            [parent->received removeAllObjects];
            NSEvent *event = [TypedEvent eventOfType: cases[i].type at: NSMakePoint(120, 20) in: window];
            [window sendEvent: event];
            CHECK([parent->received isEqual: @[ cases[i].selector ]], "event type %lu over the child reached %s",
                  (unsigned long) cases[i].type, [[parent->received description] UTF8String]);
        }

        [parent->received removeAllObjects];
        [window makeFirstResponder: parent];
        [window sendEvent: [TypedEvent eventOfType: NSEventTypeChangeMode at: NSMakePoint(10, 80) in: window]];
        CHECK([parent->received isEqual: @[ @"changeModeWithEvent:" ]], "a change-mode event reached %s",
              [[parent->received description] UTF8String]);

        [parent->received removeAllObjects];
        [window sendEvent: [NSEvent otherEventWithType: NSEventTypeApplicationDefined
                                              location: NSMakePoint(120, 20)
                                         modifierFlags: 0
                                             timestamp: 0
                                          windowNumber: [window windowNumber]
                                               context: nil
                                               subtype: 0
                                                 data1: 0
                                                 data2: 0]];
        CHECK([parent->received count] == 0, "an application-defined event reached %s",
              [[parent->received description] UTF8String]);
        [window close];
    }
    printf(failures ? "FAIL (%d)\n" : "WINDOW SEND EVENT TYPES PASS\n", failures);
    return failures != 0;
}

// Quirk test: a left click on an image view the user cannot edit goes to the next responder, as an item view under
// the image (a collection view item, a table row) relies on; the image view does not send its action. See the QUIRK
// comment at -[NSImageView mouseDown:].
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface RecordingView : NSView {
@public
    int mouseDowns;
}
@end

@implementation RecordingView
- (void) mouseDown: (NSEvent *) event {
    mouseDowns++;
}
@end

@interface Target : NSObject {
@public
    int actions;
}
@end

@implementation Target
- (void) clicked: (id) sender {
    actions++;
}
@end

static NSEvent *mouse(NSEventType type, NSWindow *window, NSPoint location) {
    return [NSEvent mouseEventWithType: type
                              location: location
                         modifierFlags: 0
                             timestamp: [[NSProcessInfo processInfo] systemUptime]
                          windowNumber: [window windowNumber]
                               context: nil
                           eventNumber: 0
                            clickCount: 1
                              pressure: 1];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 200, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        RecordingView *item = [[[RecordingView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
        NSImageView *image = [[[NSImageView alloc] initWithFrame: NSMakeRect(20, 20, 100, 100)] autorelease];
        Target *target = [[[Target alloc] init] autorelease];
        [image setImage: [NSImage imageNamed: NSImageNameCaution]];
        [image setTarget: target];
        [image setAction: @selector(clicked:)];
        [item addSubview: image];
        [window setContentView: item];
        [window makeKeyAndOrderFront: nil];

        NSPoint outside = NSMakePoint(160, 160), inImage = NSMakePoint(70, 70);
        [window sendEvent: mouse(NSEventTypeLeftMouseDown, window, outside)];
        [window sendEvent: mouse(NSEventTypeLeftMouseUp, window, outside)];
        CHECK(item->mouseDowns == 1, "a click beside the image reached the view %d times, expected 1", item->mouseDowns);

        CHECK([item hitTest: inImage] == image, "the click lands on the image view");
        CHECK(![image isEditable], "an image view is not editable by default");

        // The release is queued so that a view tracking the click until mouse up returns.
        [NSApp postEvent: mouse(NSEventTypeLeftMouseUp, window, inImage) atStart: NO];
        [window sendEvent: mouse(NSEventTypeLeftMouseDown, window, inImage)];
        CHECK(item->mouseDowns == 2, "the view under the image got %d mouse downs, expected 2", item->mouseDowns);
        CHECK(target->actions == 0, "the image view sent its action %d times", target->actions);
    }
    printf(failures ? "FAIL (%d)\n" : "IMAGEVIEW CLICK FORWARDING PASS\n", failures);
    return failures != 0;
}

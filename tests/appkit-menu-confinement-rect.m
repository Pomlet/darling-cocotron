// CFLAGS: -framework Foundation -framework AppKit
//
// A menu's delegate can confine where the menu appears with -confinementRectForMenu:onScreen: (NSMenuDelegate,
// macOS 10.6): a menu popped up outside that rectangle is moved into it; NSZeroRect leaves the screen's area.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface Confining : NSObject <NSMenuDelegate> {
@public
    NSRect rect;
    int asked;
}
@end

@implementation Confining
- (NSRect) confinementRectForMenu: (NSMenu *) menu onScreen: (NSScreen *) screen {
    asked++;
    return rect;
}
@end

static NSRect shownFrame(NSMenu *menu, NSPoint location) {
    __block NSRect frame = NSZeroRect;
    NSTimer *timer = [NSTimer timerWithTimeInterval: 0.5 repeats: NO block: ^(NSTimer *t) {
        for (NSWindow *window in [NSApp windows])
            if ([window isVisible])
                frame = [window frame];
        [menu cancelTracking];
    }];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
    [menu popUpMenuPositioningItem: nil atLocation: location inView: nil];
    return frame;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Menu"] autorelease];
        [menu addItemWithTitle: @"One" action: NULL keyEquivalent: @""];
        [menu addItemWithTitle: @"Two" action: NULL keyEquivalent: @""];
        Confining *delegate = [[[Confining alloc] init] autorelease];
        [menu setDelegate: delegate];

        delegate->rect = NSMakeRect(300, 300, 200, 200);
        NSRect frame = shownFrame(menu, NSMakePoint(100, 100));
        CHECK(delegate->asked > 0, "the delegate was not asked");
        CHECK(NSContainsRect(delegate->rect, frame), "menu at %s, outside the confinement rect",
              [NSStringFromRect(frame) UTF8String]);

        delegate->rect = NSZeroRect;
        frame = shownFrame(menu, NSMakePoint(100, 400));
        CHECK(NSMinX(frame) == 100 && NSMaxY(frame) == 400, "with NSZeroRect the menu is at %s, not below (100, 400)",
              [NSStringFromRect(frame) UTF8String]);
    }
    printf(failures ? "FAIL (%d)\n" : "MENU CONFINEMENT RECT PASS\n", failures);
    return failures != 0;
}

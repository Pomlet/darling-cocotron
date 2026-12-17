// Copyright (C) 2026 Lubos Dolezel
//
// -[NSWindow makeFirstResponder:nil] makes the window itself the first responder and reports
// success, unless the current first responder refuses to resign. Documented for
// -makeFirstResponder: (https://developer.apple.com/documentation/appkit/nswindow/makefirstresponder(_:)).
// Callers that clear the focus with nil before moving it elsewhere stop when this returns NO.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Focusable : NSView {
@public
    BOOL refuseResign;
    int resigns;
}
@end
@implementation Focusable
- (BOOL) acceptsFirstResponder { return YES; }
- (BOOL) resignFirstResponder { resigns++; return !refuseResign; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: YES];
        Focusable *view = [[Focusable alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
        [[window contentView] addSubview: view];

        CHECK([window makeFirstResponder: view]);
        CHECK([window firstResponder] == view);

        CHECK([window makeFirstResponder: nil]);
        CHECK([window firstResponder] == window);
        CHECK(view->resigns == 1);

        CHECK([window makeFirstResponder: nil]);
        CHECK([window firstResponder] == window);

        CHECK([window makeFirstResponder: view]);
        view->refuseResign = YES;
        CHECK(![window makeFirstResponder: nil]);
        CHECK([window firstResponder] == view);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}

// Copyright (C) 2026 Lubos Dolezel
// -accessibilityFocusedUIElement and -accessibilityHitTest: on views, windows and the application.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL: %s (line %d)\n", #cond, __LINE__); failures++; } } while (0)

@interface Field : NSView @end
@implementation Field
- (BOOL) acceptsFirstResponder { return YES; }
- (BOOL) isAccessibilityElement { return YES; }
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: YES];
        NSView *content = [window contentView];
        Field *left = [[[Field alloc] initWithFrame: NSMakeRect(10, 10, 100, 50)] autorelease];
        Field *right = [[[Field alloc] initWithFrame: NSMakeRect(150, 10, 100, 50)] autorelease];
        [content addSubview: left];
        [content addSubview: right];

        CHECK([left accessibilityFocusedUIElement] == left);
        CHECK([right respondsToSelector: @selector(accessibilityHitTest:)]);

        [window makeFirstResponder: right];
        CHECK([window accessibilityFocusedUIElement] == right);
        // Legacy attribute-based callers send the same message to any element.
        CHECK([(id) window accessibilityFocusedUIElement] == right);
        CHECK([app accessibilityFocusedUIElement] != nil);

        NSRect frame = [right accessibilityFrame];
        NSPoint inside = NSMakePoint(NSMidX(frame), NSMidY(frame));
        CHECK([window accessibilityHitTest: inside] == right);
        CHECK([right accessibilityHitTest: inside] == right);

        frame = [left accessibilityFrame];
        CHECK([window accessibilityHitTest: NSMakePoint(NSMidX(frame), NSMidY(frame))] == left);
        [window release];
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}

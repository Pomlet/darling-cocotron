/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// -isResizable and -isMiniaturizable follow the window's style mask, also for panels and after the mask changes.
// No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 200, 100);
        NSWindow *plain = [[NSWindow alloc] initWithContentRect: frame styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered defer: YES];
        expect(![plain isResizable] && ![plain isMiniaturizable], "a titled-only window is neither");
        [plain setStyleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable];
        expect([plain isResizable] && ![plain isMiniaturizable], "adding the resizable mask makes it resizable");
        [plain release];

        NSWindow *full = [[NSWindow alloc] initWithContentRect: frame
                                                     styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                                | NSWindowStyleMaskMiniaturizable
                                                       backing: NSBackingStoreBuffered defer: YES];
        expect([full isResizable] && [full isMiniaturizable], "a resizable, miniaturizable window is both");
        [full release];

        NSPanel *panel = [[NSPanel alloc] initWithContentRect: frame
                                                    styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                      backing: NSBackingStoreBuffered defer: YES];
        expect([panel isResizable], "a resizable panel is resizable");
        [panel release];
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}

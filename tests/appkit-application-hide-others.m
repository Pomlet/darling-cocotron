// CFLAGS: -framework Foundation -framework AppKit
//
// -hideOtherApplications: leaves the application itself shown, and -unhideAllApplications: unhides it too
// (https://developer.apple.com/documentation/appkit/nsapplication/unhideallapplications(_:)).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 150)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window orderFront: nil];

        [NSApp hideOtherApplications: nil];
        CHECK(![NSApp isHidden] && [window isVisible], "hiding the others hid this application");

        [NSApp hide: nil];
        CHECK([NSApp isHidden], "hide: did not hide");
        [NSApp unhideAllApplications: nil];
        CHECK(![NSApp isHidden] && [window isVisible], "unhiding all left this application hidden");
        [window close];
    }
    printf(failures ? "FAIL (%d)\n" : "HIDE OTHERS PASS\n", failures);
    return failures != 0;
}

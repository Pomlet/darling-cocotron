// CFLAGS: -framework Foundation -framework AppKit
//
// NSButton's periodic delay and interval are its cell's
// (https://developer.apple.com/documentation/appkit/nsbutton/setperiodicdelay(_:interval:)), and
// -setTitleWithMnemonic: sets the title.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 24)] autorelease];
        float delay = -1, interval = -1;

        [button setPeriodicDelay: 0.5f interval: 0.25f];
        [[button cell] getPeriodicDelay: &delay interval: &interval];
        CHECK(delay == 0.5f && interval == 0.25f, "the cell has %g and %g", delay, interval);

        [[button cell] setPeriodicDelay: 0.3f interval: 0.1f];
        [button getPeriodicDelay: &delay interval: &interval];
        CHECK(delay == 0.3f && interval == 0.1f, "the button reports %g and %g", delay, interval);

        [button setTitleWithMnemonic: @"Repeat"];
        CHECK([[button title] isEqualToString: @"Repeat"], "title %s", [[button title] UTF8String]);
    }
    printf(failures ? "FAIL (%d)\n" : "BUTTON PERIODIC PASS\n", failures);
    return failures != 0;
}

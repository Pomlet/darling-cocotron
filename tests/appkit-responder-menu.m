// NSResponder's menu is a settable property for every responder (NSResponder documentation), not only views: a view
// controller or window controller keeps the menu it is given.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

static void roundTrip(NSResponder *responder, const char *name) {
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Context"] autorelease];
    @try {
        CHECK([responder menu] == nil, "%s starts with a menu", name);
        [responder setMenu: menu];
        CHECK([responder menu] == menu, "%s does not keep its menu", name);
        [responder setMenu: nil];
        CHECK([responder menu] == nil, "%s keeps its menu after it is cleared", name);
    } @catch (NSException *exception) {
        CHECK(NO, "%s raised %s", name, [[exception reason] UTF8String]);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        roundTrip([[[NSResponder alloc] init] autorelease], "a responder");
        roundTrip([[[NSViewController alloc] init] autorelease], "a view controller");
        roundTrip([[[NSWindowController alloc] initWithWindow: nil] autorelease], "a window controller");
    }
    printf(failures ? "FAIL (%d)\n" : "RESPONDER MENU PASS\n", failures);
    return failures != 0;
}

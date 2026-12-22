// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test (NSView.m, -setBackgroundColor:): a plain NSView, such as an NSBox's content view,
// accepts -setBackgroundColor: and returns the colour from -backgroundColor; nil clears it. Observed on
// macOS 27.2.1 (26B131).
// No ARC, no display server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface NSView (BackgroundColorQuirk)
- (NSColor *) backgroundColor;
- (void) setBackgroundColor: (NSColor *) color;
@end

int main(void) {
    @autoreleasepool {
        NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 80, 40)] autorelease];
        CHECK([view respondsToSelector: @selector(setBackgroundColor:)]);
        CHECK([view backgroundColor] == nil);

        NSColor *color = [NSColor colorWithCalibratedRed: 0.2 green: 0.4 blue: 0.6 alpha: 1];
        [view setBackgroundColor: color];
        CHECK([[view backgroundColor] isEqual: color]);

        [view setBackgroundColor: nil];
        CHECK([view backgroundColor] == nil);
    }

    printf("plain view background color: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}

// CFLAGS: -framework Foundation -framework AppKit
//
// +setUserFont: and +setUserFixedPitchFont: choose the fonts +userFontOfSize: and +userFixedPitchFontOfSize: return,
// at the size asked for or, for 0, the chosen font's own; nil goes back to the default
// (https://developer.apple.com/documentation/appkit/nsfont/setuser(_:)).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

static void check(const char *what, NSFont *(^get)(CGFloat), void (^set)(NSFont *), NSFont *chosen) {
    NSString *defaultName = [get(0) fontName];
    CGFloat defaultSize = [get(0) pointSize];
    CHECK(![defaultName isEqualToString: [chosen fontName]], "%s: the default is already %s", what,
          [defaultName UTF8String]);

    set(chosen);
    CHECK([[get(0) fontName] isEqualToString: [chosen fontName]] && [get(0) pointSize] == [chosen pointSize],
          "%s: size 0 gave %s %g", what, [[get(0) fontName] UTF8String], [get(0) pointSize]);
    CHECK([[get(30) fontName] isEqualToString: [chosen fontName]] && [get(30) pointSize] == 30,
          "%s: size 30 gave %s %g", what, [[get(30) fontName] UTF8String], [get(30) pointSize]);

    set(nil);
    CHECK([[get(0) fontName] isEqualToString: defaultName] && [get(0) pointSize] == defaultSize,
          "%s: nil left %s %g", what, [[get(0) fontName] UTF8String], [get(0) pointSize]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFont *bold = [NSFont boldSystemFontOfSize: 17];
        check("user font", ^(CGFloat size) { return [NSFont userFontOfSize: size]; },
              ^(NSFont *font) { [NSFont setUserFont: font]; }, bold);
        check("fixed pitch user font", ^(CGFloat size) { return [NSFont userFixedPitchFontOfSize: size]; },
              ^(NSFont *font) { [NSFont setUserFixedPitchFont: font]; }, bold);
    }
    printf(failures ? "FAIL (%d)\n" : "SET USER FONT PASS\n", failures);
    return failures != 0;
}

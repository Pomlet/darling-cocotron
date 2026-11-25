// Copyright (C) 2026 Lubos Dolezel
//
// NSControl baseWritingDirection
// (https://developer.apple.com/documentation/appkit/nscontrol/basewritingdirection) is the
// cell's: setting it on either is visible through both, and the cell's text uses it.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

int main(void) {
    @autoreleasepool {
        NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)];
        [field setStringValue: @"text"];
        CHECK([field baseWritingDirection] == NSWritingDirectionNatural, "default %ld", (long) [field baseWritingDirection]);

        [field setBaseWritingDirection: NSWritingDirectionRightToLeft];
        CHECK([[field cell] baseWritingDirection] == NSWritingDirectionRightToLeft, "cell did not get it");
        CHECK([field baseWritingDirection] == NSWritingDirectionRightToLeft, "control getter");

        [[field cell] setBaseWritingDirection: NSWritingDirectionLeftToRight];
        CHECK([field baseWritingDirection] == NSWritingDirectionLeftToRight, "control does not read the cell");

        NSParagraphStyle *style = [[[field cell] attributedStringValue] attribute: NSParagraphStyleAttributeName
                                                                          atIndex: 0
                                                                   effectiveRange: NULL];
        CHECK([style baseWritingDirection] == NSWritingDirectionLeftToRight, "paragraph style %ld", (long) [style baseWritingDirection]);
        [field release];
    }
    printf("%s\n", failures ? "FAILED" : "PASS");
    return failures != 0;
}

/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A token field made in code has a token field cell, so the token properties set on either reach the same cell.
// Until set, the tokenizing set is the class default. No ARC.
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
        expect([NSTokenField cellClass] == [NSTokenFieldCell class], "NSTokenField's cell class is NSTokenFieldCell");

        NSTokenField *field = [[NSTokenField alloc] initWithFrame: NSMakeRect(0, 0, 200, 22)];
        NSTokenFieldCell *cell = [field cell];
        expect([cell isKindOfClass: [NSTokenFieldCell class]], "a token field made in code has a token field cell");
        expect([[field tokenizingCharacterSet] isEqual: [NSTokenField defaultTokenizingCharacterSet]],
               "the tokenizing set starts as the default");

        [cell setCompletionDelay: 0.25];
        expect([field completionDelay] == 0.25, "the field reports the delay set on its cell");
        [field setTokenStyle: NSTokenStyleRounded];
        expect([cell tokenStyle] == NSTokenStyleRounded, "the cell reports the style set on its field");
        NSCharacterSet *semicolon = [NSCharacterSet characterSetWithCharactersInString: @";"];
        [field setTokenizingCharacterSet: semicolon];
        expect([[cell tokenizingCharacterSet] isEqual: semicolon], "the cell reports the set given to its field");
        [field release];
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}

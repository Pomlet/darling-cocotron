/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSTextField answers allowsCharacterPickerTouchBarItem and keeps the value set on it, as text views do. The default
// is not documented; it is read only for being a BOOL. No ARC.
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
        for (Class cls in @[[NSTextField class], [NSSecureTextField class], [NSSearchField class]]) {
            NSTextField *field = [[cls alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)];
            BOOL initial = [field allowsCharacterPickerTouchBarItem];
            expect(initial == YES || initial == NO, "a new field answers allowsCharacterPickerTouchBarItem");
            [field setAllowsCharacterPickerTouchBarItem: NO];
            expect(![field allowsCharacterPickerTouchBarItem], "the field keeps NO");
            [field setAllowsCharacterPickerTouchBarItem: YES];
            expect([field allowsCharacterPickerTouchBarItem], "the field keeps YES");
            [field release];
        }
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}

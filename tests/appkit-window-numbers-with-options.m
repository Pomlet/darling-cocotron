// Copyright (C) 2026 Lubos Dolezel
//
// +[NSWindow windowNumbersWithOptions:] (macOS 10.6). The header documents it as the numbers of
// all visible windows that satisfy the options, front to back on the active space; with no
// options only the calling application's windows count. NSWindowNumberListAllApplications and
// NSWindowNumberListAllSpaces widen that; here only this application's windows are known and
// there is one space, so they return the same list.
// Checks: an ordered-out window is missing, ordered-in windows are listed front to back, a
// panel is listed, and both options return the same list. On master the method is unimplemented
// and returns nil.
// Needs a display.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSWindow *make(Class cls, CGFloat x)
{
    return [[cls alloc] initWithContentRect:NSMakeRect(x, 100, 200, 150) styleMask:NSWindowStyleMaskTitled
                                    backing:NSBackingStoreBuffered defer:NO];
}

static void settle(void)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *back = make([NSWindow class], 100), *front = make([NSWindow class], 200), *hidden = make([NSWindow class], 300);
        NSPanel *panel = (NSPanel *)make([NSPanel class], 400);

        [back makeKeyAndOrderFront:nil];
        settle();
        [front makeKeyAndOrderFront:nil];
        [panel orderFront:nil];
        settle();

        NSArray *numbers = [NSWindow windowNumbersWithOptions:0];
        NSNumber *b = @([back windowNumber]), *f = @([front windowNumber]), *p = @([panel windowNumber]);

        CHECK(numbers != nil);
        CHECK([numbers containsObject:b]);
        CHECK([numbers containsObject:f]);
        CHECK([numbers containsObject:p]);
        CHECK(![numbers containsObject:@([hidden windowNumber])]);
        CHECK([numbers indexOfObject:f] < [numbers indexOfObject:b]);
        CHECK([[NSWindow windowNumbersWithOptions:NSWindowNumberListAllApplications | NSWindowNumberListAllSpaces]
                isEqualToArray:numbers]);

        [front orderOut:nil];
        settle();
        CHECK(![[NSWindow windowNumbersWithOptions:0] containsObject:f]);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}

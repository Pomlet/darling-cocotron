/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSButton springLoaded] is NO for a new button and keeps what it is set
 * to, through both the setter and key-value coding.
 *
 * No display needed. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void)
{
    @autoreleasepool {
        NSButton *button = [[[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)] autorelease];
        expect(![button isSpringLoaded], "a new button is not spring-loaded");

        [button setSpringLoaded:YES];
        expect([button isSpringLoaded], "setSpringLoaded:YES is kept");

        [button setValue:@NO forKey:@"springLoaded"];
        expect(![[button valueForKey:@"springLoaded"] boolValue], "key-value coding reaches the property");
    }
    printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
    return failures != 0;
}

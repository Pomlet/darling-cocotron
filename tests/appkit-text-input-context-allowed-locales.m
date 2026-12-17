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
        NSTextView *view = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)] autorelease];
        NSTextInputContext *context = [[[NSTextInputContext alloc] initWithClient:view] autorelease];
        expect([context allowedInputSourceLocales] == nil, "a new context allows every input source");

        NSMutableArray *locales = [NSMutableArray arrayWithObject:@"en"];
        [context setAllowedInputSourceLocales:locales];
        [locales addObject:@"ja"];
        expect([[context allowedInputSourceLocales] isEqual:@[ @"en" ]], "the locales are copied");

        [context setAllowedInputSourceLocales:nil];
        expect([context allowedInputSourceLocales] == nil, "nil lifts the restriction");
    }
    printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
    return failures != 0;
}

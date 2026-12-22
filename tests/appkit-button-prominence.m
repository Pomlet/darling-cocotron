/*
 * -[NSButton tintProminence] and -[NSButton borderShape] start as automatic and
 * keep what they are set to, through both the setters and key-value coding.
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
        expect([button tintProminence] == NSTintProminenceAutomatic, "a new button has automatic tint prominence");
        expect([button borderShape] == NSControlBorderShapeAutomatic, "a new button has an automatic border shape");

        [button setTintProminence:NSTintProminenceSecondary];
        expect([button tintProminence] == NSTintProminenceSecondary, "setTintProminence: is kept");

        [button setBorderShape:NSControlBorderShapeCapsule];
        expect([button borderShape] == NSControlBorderShapeCapsule, "setBorderShape: is kept");

        [button setValue:@(NSTintProminenceNone) forKey:@"tintProminence"];
        expect([[button valueForKey:@"tintProminence"] integerValue] == NSTintProminenceNone,
               "key-value coding reaches tintProminence");

        [button setValue:@(NSControlBorderShapeCircle) forKey:@"borderShape"];
        expect([[button valueForKey:@"borderShape"] integerValue] == NSControlBorderShapeCircle,
               "key-value coding reaches borderShape");
    }
    printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
    return failures != 0;
}

// CFLAGS: -framework Foundation -framework AppKit
// Windows are opaque until -setOpaque:NO: Apple's window programming guide
// ("Setting a Window's Appearance") gives YES as the default of
// -[NSWindow isOpaque]. Titled, borderless and panel windows all start
// opaque, and the property follows -setOpaque:.
//
// The program passes unchanged on macOS.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

static NSWindow *makeWindow(Class class, NSWindowStyleMask style)
{
    return [[[class alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                     styleMask: style
                                       backing: NSBackingStoreBuffered
                                         defer: YES] autorelease];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *titled = makeWindow([NSWindow class], NSWindowStyleMaskTitled);
        expect([titled isOpaque], "titled window starts opaque");

        NSWindow *borderless = makeWindow([NSWindow class], NSWindowStyleMaskBorderless);
        expect([borderless isOpaque], "borderless window starts opaque");

        NSWindow *panel = makeWindow([NSPanel class], NSWindowStyleMaskTitled | NSWindowStyleMaskUtilityWindow);
        expect([panel isOpaque], "panel starts opaque");

        NSPanel *undeferred = [[[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                          styleMask: NSWindowStyleMaskBorderless
                                                            backing: NSBackingStoreBuffered
                                                              defer: NO] autorelease];
        expect([undeferred isOpaque], "borderless panel created without deferring starts opaque");

        [titled setOpaque: NO];
        expect(![titled isOpaque], "setOpaque:NO clears it");

        [titled setOpaque: YES];
        expect([titled isOpaque], "setOpaque:YES sets it again");
    }

    if (failures == 0)
        printf("ALL PASSED\n");
    else
        printf("FAILED %d\n", failures);
    return failures != 0;
}

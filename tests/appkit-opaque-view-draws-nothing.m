// CFLAGS: -framework Foundation -framework AppKit
// An opaque view that draws nothing over a sibling, in a window without an OpenGL drawable beneath it,
// leaves the sibling's drawing alone rather than covering it with black. -isOpaque is the view's
// promise to fill its frame, which AppKit uses to skip drawing; it does not paint the view, and views
// that report opaque without filling must not black out what lies beneath them.
//
// Reads the window's backing store, so it checks what the window would present.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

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

@interface Fill : NSView
@end

@implementation Fill
- (void)drawRect:(NSRect)dirty
{
    [[NSColor redColor] set];
    NSRectFill(dirty);
}
@end

@interface Blank : NSView
@end

@implementation Blank
- (BOOL)isOpaque
{
    return YES;
}

- (void)drawRect:(NSRect)dirty
{
}
@end

// The colour of the window's backing store at x, y from the bottom left of a 40x20 window.
static void pixel(NSWindow *window, int x, int y, unsigned char rgba[4])
{
    CGImageRef image = CGBitmapContextCreateImage(window.graphicsContext.CGContext);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    unsigned char pixels[40 * 20 * 4];
    CGContextRef bitmap = CGBitmapContextCreate(pixels, 40, 20, 8, 40 * 4, space, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(bitmap, CGRectMake(0, 0, 40, 20), image);
    memcpy(rgba, pixels + ((19 - y) * 40 + x) * 4, 4);
    CGContextRelease(bitmap);
    CGColorSpaceRelease(space);
    CGImageRelease(image);
}

static void expectRed(NSWindow *window, const char *what)
{
    unsigned char rgba[4];
    pixel(window, 10, 10, rgba);
    expect(rgba[0] >= 254 && rgba[1] <= 1 && rgba[2] <= 1, "%s: (10, 10) is %d,%d,%d", what, rgba[0], rgba[1], rgba[2]);
}

static void run(BOOL layered)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 40, 20)
                                                   styleMask:NSWindowStyleMaskBorderless
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    NSView *content = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 40, 20)] autorelease];
    [content setWantsLayer:layered];
    [window setContentView:content];
    [content addSubview:[[[Fill alloc] initWithFrame:NSMakeRect(0, 0, 40, 20)] autorelease]];
    [content addSubview:[[[Blank alloc] initWithFrame:NSMakeRect(0, 0, 20, 20)] autorelease]];
    [window orderFront:nil];
    [window display];

    expectRed(window, layered ? "layer-backed: the sibling shows through the blank opaque view"
                              : "the sibling shows through the blank opaque view");
    [window close];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        run(NO);
        run(YES);
    }

    if (failures == 0)
        printf("ALL PASSED\n");
    else
        printf("FAILED %d\n", failures);
    return failures != 0;
}

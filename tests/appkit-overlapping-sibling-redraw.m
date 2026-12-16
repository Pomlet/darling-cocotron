// CFLAGS: -framework Foundation -framework AppKit
// A view that redraws stays beneath the views above it. Later siblings of the view, or of one of its
// ancestors, that overlap the redrawn area show over it afterwards, as the layers of a window of a
// program built against the 10.14 SDK or later composite in subview order (AppKit release notes for
// macOS 10.14). A hidden sibling stays hidden.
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
@property(retain) NSColor *color;
@end

@implementation Fill
- (BOOL)isOpaque
{
    return YES;
}

- (void)drawRect:(NSRect)dirty
{
    [self.color set];
    NSRectFill(dirty);
}
@end

static Fill *fill(NSRect frame, NSColor *color)
{
    Fill *view = [[[Fill alloc] initWithFrame:frame] autorelease];
    view.color = color;
    return view;
}

// The colour of the window's backing store at x, y from the bottom left of a 60x20 window.
static void pixel(NSWindow *window, int x, int y, unsigned char rgba[4])
{
    CGImageRef image = CGBitmapContextCreateImage(window.graphicsContext.CGContext);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    unsigned char pixels[60 * 20 * 4];
    CGContextRef bitmap = CGBitmapContextCreate(pixels, 60, 20, 8, 60 * 4, space, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(bitmap, CGRectMake(0, 0, 60, 20), image);
    memcpy(rgba, pixels + ((19 - y) * 60 + x) * 4, 4);
    CGContextRelease(bitmap);
    CGColorSpaceRelease(space);
    CGImageRelease(image);
}

static void expectColour(NSWindow *window, int x, int y, int red, int green, int blue, const char *what)
{
    unsigned char rgba[4];
    pixel(window, x, y, rgba);
    expect(abs(rgba[0] - red) <= 1 && abs(rgba[1] - green) <= 1 && abs(rgba[2] - blue) <= 1,
           "%s: (%d, %d) is %d,%d,%d", what, x, y, rgba[0], rgba[1], rgba[2]);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 60, 20)
                                                       styleMask:NSWindowStyleMaskBorderless
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        NSView *content = fill(NSMakeRect(0, 0, 60, 20), [NSColor blackColor]);
        [window setContentView:content];

        // lower spans 0-30, its sibling above 20-40; group (30-60) holds nested (0-20 in it, so
        // 30-50), and the sibling of group above it, cover, spans 45-55. hidden lies over lower.
        Fill *lower = fill(NSMakeRect(0, 0, 30, 20), [NSColor blueColor]);
        Fill *upper = fill(NSMakeRect(20, 0, 20, 20), [NSColor redColor]);
        Fill *group = fill(NSMakeRect(30, 0, 30, 20), [NSColor whiteColor]);
        Fill *nested = fill(NSMakeRect(0, 0, 20, 20), [NSColor greenColor]);
        Fill *cover = fill(NSMakeRect(45, 0, 10, 20), [NSColor yellowColor]);
        Fill *hidden = fill(NSMakeRect(0, 0, 10, 20), [NSColor magentaColor]);
        [hidden setHidden:YES];
        [content addSubview:lower];
        [content addSubview:hidden];
        [content addSubview:upper];
        [group addSubview:nested];
        [content addSubview:group];
        [content addSubview:cover];
        [window orderFront:nil];
        [window display];

        expectColour(window, 25, 10, 255, 0, 0, "initially the upper sibling covers the lower one");

        [lower setNeedsDisplay:YES];
        [window displayIfNeeded];
        expectColour(window, 25, 10, 255, 0, 0, "after the lower sibling redraws, the upper one still covers it");
        expectColour(window, 10, 10, 0, 0, 255, "the lower sibling shows where nothing covers it");
        expectColour(window, 5, 10, 0, 0, 255, "a hidden sibling stays hidden");

        [lower displayRect:NSMakeRect(0, 0, 30, 20)];
        expectColour(window, 25, 10, 255, 0, 0, "after -displayRect: of the lower sibling, the upper one covers it");

        [nested setNeedsDisplay:YES];
        [window displayIfNeeded];
        expectColour(window, 47, 10, 255, 255, 0, "a sibling above the ancestor covers a redrawn subview");
        expectColour(window, 40, 10, 0, 255, 0, "the subview shows where nothing covers it");

        [window close];
    }

    if (failures == 0)
        printf("ALL PASSED\n");
    else
        printf("FAILED %d\n", failures);
    return failures != 0;
}

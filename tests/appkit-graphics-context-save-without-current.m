// (Pomlet). +saveGraphicsState with no current context saves that, so the matching
// +restoreGraphicsState clears a context made current in between; nested saves still restore
// their own context. No ARC, no display server.
#import <AppKit/AppKit.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

static NSGraphicsContext *bitmapContext(void) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 2 pixelsHigh: 2
        bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
        bytesPerRow: 0 bitsPerPixel: 0] autorelease];
    return [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
}

int main(void) {
    @autoreleasepool {
        NSGraphicsContext *outer = bitmapContext();
        NSGraphicsContext *inner = bitmapContext();

        [NSGraphicsContext setCurrentContext: nil];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: outer];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: inner];
        [NSGraphicsContext restoreGraphicsState];
        CHECK([NSGraphicsContext currentContext] == outer);

        [NSGraphicsContext restoreGraphicsState];
        CHECK([NSGraphicsContext currentContext] == nil);
    }
    puts("PASS");
    return 0;
}

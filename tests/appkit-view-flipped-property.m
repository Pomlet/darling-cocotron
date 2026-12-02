// (Pomlet). NSView and NSGraphicsContext declare flipped with an isFlipped getter, as
// the macOS SDK does, so both spellings compile and agree. No ARC, no display server.
#import <AppKit/AppKit.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL) isFlipped {
    return YES;
}
@end

int main(void) {
    @autoreleasepool {
        NSView *plain = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 4, 4)] autorelease];
        NSView *flipped = [[[FlippedView alloc] initWithFrame: NSMakeRect(0, 0, 4, 4)] autorelease];
        CHECK(!plain.flipped && !plain.isFlipped);
        CHECK(flipped.flipped && [flipped isFlipped]);

        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 2 pixelsHigh: 2
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: 0 bitsPerPixel: 0] autorelease];
        NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
        CHECK(context.flipped == [context isFlipped]);
    }
    puts("PASS");
    return 0;
}

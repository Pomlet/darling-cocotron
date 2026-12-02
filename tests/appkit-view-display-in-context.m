// Copyright (C) 2026 Lubos Dolezel
//
// -displayRectIgnoringOpacity:inContext: draws a view that is in no window, and its visible
// subviews at their frames, into the given context; a subview's alphaValue applies to what it
// drew, a hidden subview draws nothing, and the current graphics context is the same afterwards.
// A flipped view drawn into an unflipped context keeps its top at the top. The pixel values were
// checked on macOS (Pomlet tests/appkit/ViewOffscreenPixels.m). No ARC, no display server.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface FillView : NSView
@end

@implementation FillView
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 0.5] setFill];
    NSRectFillUsingOperation([self bounds], NSCompositingOperationSourceOver);
}
@end

@interface FlippedView : NSView
@end

@implementation FlippedView
- (BOOL) isFlipped {
    return YES;
}
@end

// The alpha of the pixel x, y counted from the bottom row of the 16x8 bitmap.
#define ALPHA(x, y) pixels[(7 - (y)) * 64 + (x) * 4 + 3]

int main(void) {
    @autoreleasepool {
        unsigned char pixels[16 * 8 * 4];
        memset(pixels, 0, sizeof(pixels));
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef bitmap = CGBitmapContextCreate(pixels, 16, 8, 8, 64, rgb, kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(rgb);
        NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithGraphicsPort: bitmap flipped: NO];
        NSGraphicsContext *before = [NSGraphicsContext currentContext];

        NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 16, 8)] autorelease];
        FillView *child = [[[FillView alloc] initWithFrame: NSMakeRect(4, 2, 8, 4)] autorelease];
        [root addSubview: child];
        [root displayRectIgnoringOpacity: [root bounds] inContext: context];
        CHECK([NSGraphicsContext currentContext] == before);

        int outside = 0, inside = 0;
        for (unsigned y = 0; y < 8; y++)
            for (unsigned x = 0; x < 16; x++) {
                unsigned alpha = ALPHA(x, y);
                if (x >= 4 && x < 12 && y >= 2 && y < 6)
                    inside += alpha >= 127 && alpha <= 128;
                else
                    outside += alpha == 0;
            }
        CHECK(inside == 32 && outside == 96);

        [child setAlphaValue: 0.5];
        memset(pixels, 0, sizeof(pixels));
        [root displayRectIgnoringOpacity: [root bounds] inContext: context];
        CHECK(ALPHA(6, 3) >= 63 && ALPHA(6, 3) <= 64);

        [child setAlphaValue: 1];
        [child setHidden: YES];
        memset(pixels, 0, sizeof(pixels));
        [root displayRectIgnoringOpacity: [root bounds] inContext: context];
        int clear = 0;
        for (unsigned i = 0; i < sizeof(pixels); i++)
            clear += pixels[i] == 0;
        CHECK(clear == sizeof(pixels));

        FlippedView *flipped = [[[FlippedView alloc] initWithFrame: NSMakeRect(0, 0, 16, 8)] autorelease];
        [flipped addSubview: [[[FillView alloc] initWithFrame: NSMakeRect(0, 0, 16, 2)] autorelease]];
        memset(pixels, 0, sizeof(pixels));
        [flipped displayRectIgnoringOpacity: [flipped bounds] inContext: context];
        CHECK(ALPHA(8, 7) >= 127 && ALPHA(8, 0) == 0);

        CGContextRelease(bitmap);
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

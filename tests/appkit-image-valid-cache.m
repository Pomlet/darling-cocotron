// Copyright (C) 2026 Lubos Dolezel
//
// -[NSImage isValid] on an image with no representations creates a cached image representation, as
// Apple's reference describes, and reuses it; an image without a positive, finite size stays invalid
// and gets none. A representation added after the cache was made is what the image draws. No ARC.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

static NSBitmapImageRep *redBitmap(void) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL pixelsWide: 4 pixelsHigh: 4 bitsPerSample: 8
                     samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
                         bytesPerRow: 16 bitsPerPixel: 32] autorelease];

    for (int i = 0; i < 16; i++) {
        unsigned char *pixel = [rep bitmapData] + i * 4;
        pixel[0] = pixel[3] = 255;
        pixel[1] = pixel[2] = 0;
    }
    return rep;
}

static BOOL drawsRed(NSImage *image) {
    unsigned char pixels[4 * 4 * 4] = {0};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 4, 4, 8, 16, rgb,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithCGContext: context flipped: NO]];
    [image drawInRect: NSMakeRect(0, 0, 4, 4) fromRect: NSZeroRect operation: NSCompositingOperationCopy fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(context);

    for (int i = 0; i < 16; i++)
        if (pixels[i * 4] != 255 || pixels[i * 4 + 1] != 0 || pixels[i * 4 + 2] != 0 || pixels[i * 4 + 3] != 255)
            return NO;
    return YES;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(4, 4)] autorelease];
        NSBitmapImageRep *rep = redBitmap();
        [image addRepresentation: rep];
        CHECK([image isValid] && [[image representations] count] == 1);
        CHECK(drawsRed(image));

        NSImage *empty = [[[NSImage alloc] initWithSize: NSMakeSize(4, 4)] autorelease];
        CHECK([[empty representations] count] == 0 && [empty isValid]);
        CHECK([[empty representations] count] == 1);
        NSImageRep *cache = [[empty representations] objectAtIndex: 0];
        CHECK([cache isKindOfClass: [NSCachedImageRep class]]);
        CHECK([empty isValid] && [[empty representations] objectAtIndex: 0] == cache);

        [empty removeRepresentation: cache];
        CHECK([empty isValid] && [[empty representations] count] == 1);

        NSImage *late = [[[NSImage alloc] initWithSize: NSMakeSize(4, 4)] autorelease];
        CHECK([late isValid]);
        [late addRepresentation: redBitmap()];
        CHECK(drawsRed(late));

        const NSSize invalid[] = {{0, 0}, {-1, 4}, {4, 0}, {NAN, 4}, {INFINITY, 4}};
        for (int i = 0; i < 5; i++) {
            NSImage *sizeless = [[[NSImage alloc] initWithSize: invalid[i]] autorelease];
            CHECK(![sizeless isValid] && [[sizeless representations] count] == 0);
        }
    }
    puts("PASS");
    return 0;
}

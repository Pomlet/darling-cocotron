// Copyright (C) 2026 Lubos Dolezel
//
// Drawing a whole, unflipped image from a representation that is not a bitmap leaves the image's
// representations as they were and reuses the cache it made: the representation draws once. A
// change of the background colour, a recache or another representation makes the image draw it
// again. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface Painter : NSObject {
@public
    int draws;
}
@end

@implementation Painter
- (void) paint: (NSCustomImageRep *) rep {
    draws++;
    [[NSColor redColor] set];
    NSRectFill(NSMakeRect(0, 0, 4, 4));
}
@end

static void draw(NSImage *image) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 4, 4, 8, 16, rgb,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithCGContext: context flipped: NO]];
    [image drawInRect: NSMakeRect(0, 0, 4, 4) fromRect: NSZeroRect operation: NSCompositingOperationCopy fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(context);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        Painter *painter = [[Painter new] autorelease];
        NSCustomImageRep *rep = [[[NSCustomImageRep alloc] initWithDrawSelector: @selector(paint:)
                                                                       delegate: painter] autorelease];
        [rep setSize: NSMakeSize(4, 4)];
        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(4, 4)] autorelease];
        [image addRepresentation: rep];

        draw(image);
        draw(image);
        CHECK(painter->draws == 1);
        CHECK([[image representations] count] == 1 && [[image representations] objectAtIndex: 0] == rep);

        [image setBackgroundColor: [NSColor blueColor]];
        draw(image);
        CHECK(painter->draws == 2);

        [image recache];
        draw(image);
        CHECK(painter->draws == 3);

        NSCustomImageRep *other = [[[NSCustomImageRep alloc] initWithDrawSelector: @selector(paint:)
                                                                         delegate: painter] autorelease];
        [other setSize: NSMakeSize(4, 4)];
        [image addRepresentation: other];
        draw(image);
        CHECK(painter->draws == 4);
        CHECK([[image representations] count] == 2);
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

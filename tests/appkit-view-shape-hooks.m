// The private hooks Darling's SwiftUI gives NSView subclasses: a
// clipping path and an alpha mask clip the view and its subviews, a mask is asked for once per
// display pass with that pass's token, and a rendered group's image replaces its subviews'
// drawing, also outside its bounds. Drawn into a bitmap; no window is shown.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

@interface Fill : NSView
@property int draws;
@end

@implementation Fill
- (void) drawRect: (NSRect) rect {
    _draws++;
    [[NSColor redColor] setFill];
    NSRectFill([self bounds]);
}
@end

@interface PathClip : NSView {
    CGPathRef _path;
}
@end

@implementation PathClip
- (CGPathRef) _darlingClippingPath {
    if (_path == NULL)
        _path = CGPathCreateWithRect(CGRectMake(0, 0, 10, 20), NULL);
    return _path;
}
@end

static CGImageRef leftHalfMask(void) {
    unsigned char bytes[20 * 20];
    for (int y = 0; y < 20; y++)
        for (int x = 0; x < 20; x++)
            bytes[y * 20 + x] = x < 10 ? 255 : 0;

    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CFDataRef data = CFDataCreate(NULL, bytes, sizeof(bytes));
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CGImageRef image = CGImageCreate(20, 20, 8, 8, 20, gray, kCGImageAlphaNone, provider, NULL, false,
                                     kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    CFRelease(data);
    CGColorSpaceRelease(gray);
    return image;
}

@interface MaskClip : NSView
@property(retain) NSMutableArray *passes;
@end

@implementation MaskClip
- (NSRect) _darlingAlphaMaskBounds {
    return [self bounds];
}
- (CGImageRef) _darlingAlphaMaskImage {
    static CGImageRef mask;
    if (mask == NULL)
        mask = leftHalfMask();
    return mask;
}
- (CGImageRef) _darlingAlphaMaskImageForDisplayPass: (NSObject *) pass {
    [_passes addObject: pass];
    return [self _darlingAlphaMaskImage];
}
@end

@interface Group : NSView
@end

@implementation Group
- (NSRect) _darlingRenderedSubtreeBounds {
    return NSInsetRect([self bounds], -5, -5);
}
- (CGImageRef) _darlingRenderedSubtreeImage {
    static CGImageRef image;
    if (image == NULL) {
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(NULL, 4, 4, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
        CGContextSetRGBFillColor(context, 0, 0, 1, 1);
        CGContextFillRect(context, CGRectMake(0, 0, 4, 4));
        image = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
        CGColorSpaceRelease(rgb);
    }
    return image;
}
@end

// Draws root into a fresh 40x40 bitmap with root at (10, 10), and returns the RGBA bytes.
static unsigned char *render(NSView *root) {
    static unsigned char pixels[40 * 40 * 4];
    memset(pixels, 0, sizeof(pixels));

    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef port = CGBitmapContextCreate(pixels, 40, 40, 8, 40 * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(port, 10, 10);
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithCGContext: port flipped: NO];
    [root displayRectIgnoringOpacity: [root bounds] inContext: context];
    CGContextRelease(port);
    CGColorSpaceRelease(rgb);
    return pixels;
}

// The pixel at x, y counted from the bottom left of the bitmap.
static const unsigned char *pixel(unsigned char *pixels, int x, int y) {
    return pixels + ((39 - y) * 40 + x) * 4;
}

static NSView *withFilledChild(NSView *parent) {
    Fill *child = [[[Fill alloc] initWithFrame: [parent bounds]] autorelease];
    [parent addSubview: child];
    return parent;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        unsigned char *pixels = render(withFilledChild([[[PathClip alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease]));
        expect(pixel(pixels, 15, 20)[0] == 255, "a clipping path keeps a subview's drawing inside it");
        expect(pixel(pixels, 25, 20)[3] == 0, "a clipping path removes a subview's drawing outside it");

        MaskClip *mask = [[[MaskClip alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
        [mask setPasses: [NSMutableArray array]];
        [mask addSubview: withFilledChild([[[MaskClip alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease])];
        [[[mask subviews] firstObject] setPasses: [mask passes]];
        pixels = render(mask);
        expect(pixel(pixels, 15, 20)[0] == 255, "an alpha mask keeps a subview's drawing where it is opaque");
        expect(pixel(pixels, 25, 20)[3] == 0, "an alpha mask removes a subview's drawing where it is clear");
        expect([[mask passes] count] == 2 && [mask passes][0] == [mask passes][1],
               "the masks of one display share its pass");
        render(mask);
        expect([[mask passes] count] == 4 && [mask passes][2] != [mask passes][0], "each display is a new pass");

        Group *group = [[[Group alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
        withFilledChild(group);
        pixels = render(group);
        expect([[[group subviews] firstObject] draws] == 0, "a rendered group's subviews do not draw themselves");
        expect(pixel(pixels, 15, 20)[2] == 255 && pixel(pixels, 15, 20)[0] == 0, "the group's image is drawn");
    }
    printf("view shape hooks: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}

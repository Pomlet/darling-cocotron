// CFLAGS: -framework Foundation -framework AppKit
//
// NSImageAbove draws the image above the title on screen and NSImageBelow below it
// (https://developer.apple.com/documentation/appkit/nscell/imageposition-swift.enum), whether or not the
// control view is flipped.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface UnflippedButton : NSButton
@end

@implementation UnflippedButton
- (BOOL) isFlipped { return NO; }
@end

static NSImage *redSquare(void) {
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
    [image lockFocus];
    [[NSColor redColor] setFill];
    NSRectFill(NSMakeRect(0, 0, 16, 16));
    [image unlockFocus];
    return image;
}

// Mean row, from the top, of the red image pixels and of the dark title pixels.
static void measure(NSButton *button, double *imageRow, double *titleRow) {
    NSView *container = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)] autorelease];
    [container addSubview: button];
    NSBitmapImageRep *rep = [button bitmapImageRepForCachingDisplayInRect: [button bounds]];
    [button cacheDisplayInRect: [button bounds] toBitmapImageRep: rep];

    double imageSum = 0, titleSum = 0;
    long imageCount = 0, titleCount = 0;
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
        for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
            NSColor *color = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
            if ([color alphaComponent] < 0.5)
                continue;
            if ([color redComponent] > 0.8 && [color greenComponent] < 0.3) {
                imageSum += y;
                imageCount++;
            } else if ([color redComponent] < 0.4 && [color greenComponent] < 0.4) {
                titleSum += y;
                titleCount++;
            }
        }
    *imageRow = imageCount ? imageSum / imageCount : -1;
    *titleRow = titleCount ? titleSum / titleCount : -1;
}

static void check(Class class, NSCellImagePosition position, const char *name) {
    NSButton *button = [[[class alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)] autorelease];
    [button setBordered: NO];
    [button setImage: redSquare()];
    [button setTitle: @"Tips"];
    [button setImagePosition: position];

    double imageRow, titleRow;
    measure(button, &imageRow, &titleRow);
    CHECK(imageRow >= 0 && titleRow >= 0, "%s: image row %.1f, title row %.1f", name, imageRow, titleRow);
    CHECK(position == NSImageAbove ? imageRow < titleRow : imageRow > titleRow, "%s: image row %.1f, title row %.1f",
          name, imageRow, titleRow);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        check([NSButton class], NSImageAbove, "above");
        check([NSButton class], NSImageBelow, "below");
        check([UnflippedButton class], NSImageAbove, "above, unflipped");
        check([UnflippedButton class], NSImageBelow, "below, unflipped");
    }
    printf(failures ? "FAIL (%d)\n" : "BUTTON IMAGE ABOVE PASS\n", failures);
    return failures != 0;
}

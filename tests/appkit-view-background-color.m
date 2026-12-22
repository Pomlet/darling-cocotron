// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test (NSView.m, paintBackgroundColor()): a plain NSView, such as an NSBox's content view,
// accepts -setBackgroundColor: and returns the colour from -backgroundColor; nil clears it. The colour
// is painted with its alpha over a view that does not override -drawRect:, with or without a layer, and
// under the drawing of a layer-backed view that does; a view without a layer that overrides -drawRect:
// does not paint it. -isOpaque stays NO. Observed on macOS 27.2.1 (26B131).
// No ARC, no display server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface NSView (BackgroundColorQuirk)
- (NSColor *) backgroundColor;
- (void) setBackgroundColor: (NSColor *) color;
@end

// Fills its left quarter with blue.
@interface LeftBlueView : NSView
@end

@implementation LeftBlueView
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithSRGBRed: 0 green: 0 blue: 1 alpha: 1] setFill];
    NSRectFill(NSMakeRect(0, 0, 20, 40));
}
@end

// The colour at x, halfway up the view.
static NSColor *pixel(NSView *view, NSInteger x) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    CGFloat scale = [rep pixelsWide] / NSWidth([view bounds]);
    return [[rep colorAtX: (NSInteger) (x * scale) y: (NSInteger) (20 * scale)]
            colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
}

static BOOL isRed(NSColor *c, CGFloat alpha) {
    return [c redComponent] > 0.9 && [c greenComponent] < 0.2 && [c blueComponent] < 0.1 &&
           [c alphaComponent] > alpha - 0.05 && [c alphaComponent] < alpha + 0.05;
}

static BOOL isBlue(NSColor *c) {
    return [c redComponent] < 0.1 && [c blueComponent] > 0.9 && [c alphaComponent] > 0.95;
}

static BOOL isClear(NSColor *c) {
    return [c alphaComponent] < 0.05;
}

int main(void) {
    @autoreleasepool {
        NSRect frame = NSMakeRect(0, 0, 80, 40);
        NSColor *red = [NSColor colorWithSRGBRed: 1 green: 0 blue: 0 alpha: 1];
        NSColor *halfRed = [NSColor colorWithSRGBRed: 1 green: 0 blue: 0 alpha: 0.5];

        NSView *view = [[[NSView alloc] initWithFrame: frame] autorelease];
        CHECK([view respondsToSelector: @selector(setBackgroundColor:)]);
        CHECK([view backgroundColor] == nil);
        CHECK(isClear(pixel(view, 40)));

        NSColor *color = [NSColor colorWithCalibratedRed: 0.2 green: 0.4 blue: 0.6 alpha: 1];
        [view setBackgroundColor: color];
        CHECK([[view backgroundColor] isEqual: color]);

        [view setBackgroundColor: nil];
        CHECK([view backgroundColor] == nil);

        for (int layer = 0; layer < 2; layer++) {
            NSView *plain = [[[NSView alloc] initWithFrame: frame] autorelease];
            [plain setWantsLayer: layer];
            [plain setBackgroundColor: red];
            CHECK(isRed(pixel(plain, 40), 1));
            CHECK(![plain isOpaque]);

            [plain setBackgroundColor: nil];
            CHECK(isClear(pixel(plain, 40)));

            NSView *translucent = [[[NSView alloc] initWithFrame: frame] autorelease];
            [translucent setWantsLayer: layer];
            [translucent setBackgroundColor: halfRed];
            CHECK(isRed(pixel(translucent, 40), 0.5));

            LeftBlueView *drawn = [[[LeftBlueView alloc] initWithFrame: frame] autorelease];
            [drawn setWantsLayer: layer];
            [drawn setBackgroundColor: red];
            CHECK(isBlue(pixel(drawn, 10)));
            if (layer)
                CHECK(isRed(pixel(drawn, 60), 1));
            else
                CHECK(isClear(pixel(drawn, 60)));

            NSView *parent = [[[NSView alloc] initWithFrame: frame] autorelease];
            [parent setWantsLayer: layer];
            NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];
            [parent addSubview: child];
            [child setBackgroundColor: red];
            CHECK(isRed(pixel(parent, 10), 1));
            CHECK(isClear(pixel(parent, 60)));
        }

        NSBox *box = [[[NSBox alloc] initWithFrame: frame] autorelease];
        NSView *content = [box contentView];
        [content setBackgroundColor: red];
        CHECK([[content backgroundColor] isEqual: red]);
    }

    printf("plain view background color: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}

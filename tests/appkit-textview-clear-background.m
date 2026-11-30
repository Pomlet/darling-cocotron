// a text view that draws a clear or translucent background shows the views behind it
// and is not opaque; an opaque background still covers them.
//  - test_clear_background: a clear background over a red parent leaves the parent red;
//  - test_translucent_background: half-transparent white over red blends to pink;
//  - test_opaque_background: an opaque white background covers the parent.
// Build: clang -framework AppKit appkit-textview-clear-background.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface RedView : NSView
@end
@implementation RedView
- (BOOL) isOpaque { return YES; }
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1] setFill];
    NSRectFill(rect);
}
@end

// The colour inside the text view, right of its text, in the parent's rendering.
static void sample(NSColor *background, BOOL *opaque, NSUInteger *c) {
    RedView *parent = [[RedView alloc] initWithFrame: NSMakeRect(0, 0, 200, 60)];
    NSTextView *text = [[NSTextView alloc] initWithFrame: NSMakeRect(10, 10, 180, 40)];

    [text setString: @"x"];
    [text setBackgroundColor: background];
    [parent addSubview: text];
    *opaque = [text isOpaque];

    NSBitmapImageRep *rep = [parent bitmapImageRepForCachingDisplayInRect: [parent bounds]];
    [parent cacheDisplayInRect: [parent bounds] toBitmapImageRep: rep];
    [rep getPixel: c atX: 150 y: 30];
}

static void test_clear_background(void) {
    BOOL opaque;
    NSUInteger c[4];

    sample([NSColor clearColor], &opaque, c);
    CHECK(!opaque);
    CHECK(c[0] == 255 && c[1] == 0 && c[2] == 0 && c[3] == 255);
}

static void test_translucent_background(void) {
    BOOL opaque;
    NSUInteger c[4];

    sample([NSColor colorWithCalibratedWhite: 1 alpha: 0.5], &opaque, c);
    CHECK(!opaque);
    CHECK(c[0] == 255 && c[1] > 100 && c[1] < 160 && c[2] > 100 && c[2] < 160 && c[3] == 255);
}

static void test_opaque_background(void) {
    BOOL opaque;
    NSUInteger c[4];

    sample([NSColor whiteColor], &opaque, c);
    CHECK(opaque);
    CHECK(c[0] == 255 && c[1] == 255 && c[2] == 255 && c[3] == 255);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_clear_background();
        test_translucent_background();
        test_opaque_background();
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}

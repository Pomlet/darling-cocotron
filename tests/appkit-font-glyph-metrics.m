// CFLAGS: -framework Foundation -framework AppKit -framework CoreText
//
// NSFont's glyph metrics: -boundingRectForGlyph: is the glyph's box scaled to the font size, -getBoundingRects:
// fills one per glyph, and -glyphWithName: returns the named glyph or -1
// (https://developer.apple.com/documentation/appkit/nsfont/glyph(withname:)). A CTFontRef bridged to NSFont answers
// the same. +fontWithDescriptor:textTransform: takes its size from the transform's scale.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFont *font = [NSFont systemFontOfSize: 20];
        NSFont *large = [NSFont fontWithDescriptor: [font fontDescriptor] size: 40];
        unichar characters[] = { 'H', 'x' };
        NSGlyph glyphs[2];
        [font getGlyphs: glyphs forCharacters: characters length: 2];

        NSRect h = [font boundingRectForGlyph: glyphs[0]];
        NSRect x = [font boundingRectForGlyph: glyphs[1]];
        CHECK(NSHeight(h) > 8 && NSHeight(h) < 20 && NSMinY(h) > -2, "H at 20 pt is %s",
              [NSStringFromRect(h) UTF8String]);
        CHECK(NSHeight(x) < NSHeight(h), "x (%g) is not shorter than H (%g)", NSHeight(x), NSHeight(h));

        NSRect largeH = [large boundingRectForGlyph: glyphs[0]];
        CHECK(fabs(NSHeight(largeH) - 2 * NSHeight(h)) < 1, "H at 40 pt is %g high, at 20 pt %g", NSHeight(largeH),
              NSHeight(h));

        NSRect rects[2];
        [font getBoundingRects: rects forGlyphs: glyphs count: 2];
        CHECK(NSEqualRects(rects[0], h) && NSEqualRects(rects[1], x), "getBoundingRects: gave %s and %s",
              [NSStringFromRect(rects[0]) UTF8String], [NSStringFromRect(rects[1]) UTF8String]);

        CTFontRef ctFont = (CTFontRef) font;
        CGRect ctRect;
        CGGlyph cgGlyph = glyphs[0];
        CTFontGetBoundingRectsForGlyphs(ctFont, kCTFontOrientationDefault, &cgGlyph, &ctRect, 1);
        CHECK(NSEqualRects(NSRectFromCGRect(ctRect), h), "CoreText's box %s differs from NSFont's",
              [NSStringFromRect(NSRectFromCGRect(ctRect)) UTF8String]);

        CHECK([font glyphWithName: @"zz-no-such-glyph"] == (NSGlyph) -1, "an unknown name gave glyph %lu",
              (unsigned long) [font glyphWithName: @"zz-no-such-glyph"]);
        NSGlyph named = [font glyphWithName: @"H"];
        CHECK(named == glyphs[0] || named == (NSGlyph) -1, "glyph \"H\" is %lu, the character H maps to %lu",
              (unsigned long) named, (unsigned long) glyphs[0]);

        NSFont *bridged = (NSFont *) CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
        CHECK([bridged glyphWithName: @"zz-no-such-glyph"] == (NSGlyph) -1, "a bridged CTFont gave %lu",
              (unsigned long) [bridged glyphWithName: @"zz-no-such-glyph"]);
        CFRelease((CTFontRef) bridged);

        NSAffineTransform *transform = [NSAffineTransform transform];
        [transform scaleBy: 30];
        NSFont *transformed = [NSFont fontWithDescriptor: [font fontDescriptor] textTransform: transform];
        CHECK([transformed pointSize] == 30, "a 30x transform gave %g pt", [transformed pointSize]);
        NSFont *plain = [NSFont fontWithDescriptor: [large fontDescriptor] textTransform: nil];
        CHECK([plain pointSize] == 40, "without a transform the descriptor's 40 pt became %g", [plain pointSize]);
    }
    printf(failures ? "FAIL (%d)\n" : "FONT GLYPH METRICS PASS\n", failures);
    return failures != 0;
}

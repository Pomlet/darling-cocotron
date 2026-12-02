// (Pomlet). Glyph outlines follow the whole text rendering matrix
// (text matrix times CTM), as Quartz documents: an "L" is drawn upright,
// upside down under a flipped CTM with the identity text matrix (QUIRK: what
// macOS does to unadjusted text in flipped contexts), upright again with a
// flipped text matrix, mirrored by a mirrored text matrix and turned by
// rotations. Each rendering is classified by the bounding-box quadrant the L
// leaves empty and by whether it is wider than tall.
// usage: onyx2d-glyph-orientation tests/fixtures/fonts/DejaVuSans.ttf
#import <Foundation/Foundation.h>
#import <CoreText/CoreText.h>
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

enum { S = 64 };
enum { TL, TR, BL, BR };

static const char *names[] = { "top left", "top right", "bottom left", "bottom right" };
static CGFontRef font;
static CGGlyph glyph;
static int failures;

typedef struct {
	const char *what;
	BOOL flipCTM;
	CGFloat rotation;
	CGAffineTransform textMatrix;
	int empty;
	BOOL wide;
} Case;

static void expectOrientation(Case c) {
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGContextRef ctx = CGBitmapContextCreate(NULL, S, S, 8, S * 4, cs,
			kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
	CGColorSpaceRelease(cs);
	CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
	CGContextFillRect(ctx, CGRectMake(0, 0, S, S));
	CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);

	CGContextTranslateCTM(ctx, S / 2, S / 2);
	if (c.flipCTM)
		CGContextScaleCTM(ctx, 1, -1);
	CGContextRotateCTM(ctx, c.rotation * M_PI / 180);
	CGContextSetFont(ctx, font);
	CGContextSetFontSize(ctx, 28);
	CGContextSetTextMatrix(ctx, c.textMatrix);
	CGContextShowGlyphsAtPoint(ctx, 0, 0, &glyph, 1);

	// Row 0 of the bitmap is the top of the image.
	const unsigned char *p = CGBitmapContextGetData(ctx);
	int minX = S, minY = S, maxX = -1, maxY = -1;
	for (int y = 0; y < S; y++)
		for (int x = 0; x < S; x++)
			if (255 - p[(y * S + x) * 4 + 1] > 64) {
				if (x < minX) minX = x;
				if (x > maxX) maxX = x;
				if (y < minY) minY = y;
				if (y > maxY) maxY = y;
			}

	if (maxX < 0) {
		printf("FAIL: %s: nothing drawn\n", c.what);
		failures++;
		CGContextRelease(ctx);
		return;
	}

	double midX = (minX + maxX) / 2.0, midY = (minY + maxY) / 2.0;
	long ink[4] = { 0 };
	for (int y = minY; y <= maxY; y++)
		for (int x = minX; x <= maxX; x++) {
			int quadrant = (y > midY ? 2 : 0) + (x > midX ? 1 : 0);
			ink[quadrant] += 255 - p[(y * S + x) * 4 + 1];
		}

	int empty = 0;
	for (int i = 1; i < 4; i++)
		if (ink[i] < ink[empty])
			empty = i;

	BOOL wide = maxX - minX > maxY - minY;
	BOOL ok = empty == c.empty && wide == c.wide;
	printf("%s: %s: empty %s, %s\n", ok ? "PASS" : "FAIL", c.what, names[empty],
			wide ? "wide" : "tall");
	if (!ok)
		failures++;
	CGContextRelease(ctx);
}

int main(int argc, char **argv) {
	@autoreleasepool {
		if (argc < 2) {
			printf("usage: onyx2d-glyph-orientation DejaVuSans.ttf\n");
			return 2;
		}

		NSData *data = [NSData dataWithContentsOfFile: [NSString stringWithUTF8String: argv[1]]];
		CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) data);
		font = CGFontCreateWithDataProvider(provider);
		CGDataProviderRelease(provider);
		if (font == NULL) {
			printf("FAIL: font loads\n");
			return 1;
		}

		CTFontRef ct = CTFontCreateWithGraphicsFont(font, 28, NULL, NULL);
		UniChar ch = 'L';
		if (!CTFontGetGlyphsForCharacters(ct, &ch, &glyph, 1)) {
			printf("FAIL: no glyph for L\n");
			return 1;
		}
		CFRelease(ct);

		CGAffineTransform identity = CGAffineTransformIdentity;
		CGAffineTransform flipY = CGAffineTransformMakeScale(1, -1);
		CGAffineTransform flipX = CGAffineTransformMakeScale(-1, 1);

		expectOrientation((Case){ "upright", NO, 0, identity, TR, NO });
		expectOrientation((Case){ "flipped CTM", YES, 0, identity, BR, NO });
		expectOrientation((Case){ "flipped CTM and text matrix", YES, 0, flipY, TR, NO });
		expectOrientation((Case){ "mirrored text matrix", NO, 0, flipX, TL, NO });
		expectOrientation((Case){ "half turn", NO, 180, identity, BL, NO });
		expectOrientation((Case){ "quarter turn", NO, 90, identity, TL, YES });
		expectOrientation((Case){ "flipped CTM and quarter turn", YES, 90, identity, BL, YES });

		CGFontRelease(font);
	}
	return failures != 0;
}

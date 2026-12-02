// (Pomlet). -[CALayer display] tells the delegate -layerWillDraw:
// before -drawLayer:inContext:, and draws at contentsScale: the context maps
// one point to contentsScale pixels and a bitmap image contents is that many
// pixels wide. macOS keeps a backing store rather than a CGImage as contents,
// so the pixel size is only checked when the contents is an image.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
	printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

@interface DrawRecorder : NSObject <CALayerDelegate> {
@public
	int willDraw, draws, willDrawBeforeDraw;
	CGAffineTransform ctm;
}
@end

@implementation DrawRecorder
- (void) layerWillDraw: (CALayer *) layer {
	willDraw++;
}

- (void) drawLayer: (CALayer *) layer inContext: (CGContextRef) context {
	if (willDraw > draws)
		willDrawBeforeDraw++;
	draws++;
	ctm = CGContextGetCTM(context);
}
@end

int main(void) {
	@autoreleasepool {
		DrawRecorder *recorder = [[DrawRecorder alloc] init];
		CALayer *layer = [CALayer layer];
		layer.bounds = CGRectMake(0, 0, 10, 5);
		layer.contentsScale = 2;
		layer.delegate = recorder;

		[layer display];

		expect(recorder->draws == 1, "display draws once");
		expect(recorder->willDraw == 1 && recorder->willDrawBeforeDraw == 1,
				"layerWillDraw: comes before drawLayer:inContext:");
		expect(fabs(recorder->ctm.a) == 2 && fabs(recorder->ctm.d) == 2,
				"the context maps a point to contentsScale pixels");

		id contents = layer.contents;
		if (contents != nil && CFGetTypeID((CFTypeRef) contents) == CGImageGetTypeID())
			expect(CGImageGetWidth((CGImageRef) contents) == 20 &&
							CGImageGetHeight((CGImageRef) contents) == 10,
					"the bitmap is bounds times contentsScale");

		layer.delegate = nil;
		[recorder release];
	}
	return failures != 0;
}

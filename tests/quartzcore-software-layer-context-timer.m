// Copyright (C) 2026 Lubos Dolezel
//
// Darling only: a software CALayerContext asks its display target to draw when
// the tree changes, and the target's display draws it with
// -renderInContext:atTime:. That display sets layer contents itself, as a
// layer-backed view's does, which requests a frame again; the request is
// consumed by the drawing it was made in, so one change gives one display and
// the context goes idle. A change made after a display gives exactly one more:
// after a pause on the next run loop pass, right after a frame one frame later.
// A display the target makes on its own, as for an event, does not delay it.
// No ARC, no display server.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CABase.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface Target : NSObject <CALayerContextDisplayTarget> {
@public
    unsigned requests, displays;
    CALayer *layer;
    CGContextRef bitmap;
}
@end

@implementation Target
- (void) layerContextNeedsDisplay: (CALayerContext *) context {
    ++requests;
    [self performSelector: @selector(display:) withObject: context afterDelay: 0];
}

- (void) display: (CALayerContext *) context {
    ++displays;
    // What a view's -unlockFocus does with what it drew.
    CGImageRef image = CGBitmapContextCreateImage(bitmap);
    [layer setContents: (id) image];
    CGImageRelease(image);
    [context renderInContext: bitmap atTime: CACurrentMediaTime()];
}
@end

static void change(Target *target) {
    CGImageRef image = CGBitmapContextCreateImage(target->bitmap);
    [target->layer setContents: (id) image];
    CGImageRelease(image);
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(void) {
    @autoreleasepool {
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        Target *target = [[[Target alloc] init] autorelease];
        target->bitmap = CGBitmapContextCreate(NULL, 8, 8, 8, 0, rgb, kCGImageAlphaPremultipliedFirst);
        target->layer = [CALayer layer];
        [target->layer setBounds: CGRectMake(0, 0, 8, 8)];
        CGColorSpaceRelease(rgb);

        CALayerContext *context = [[CALayerContext alloc] initWithDisplayTarget: target];
        CHECK(context != nil && [context isSoftware]);
        [context setLayer: target->layer];
        spin(0.4);
        CHECK(target->requests == 1 && target->displays == 1);

        change(target);
        spin(0.4);
        CHECK(target->requests == 2 && target->displays == 2);

        spin(0.2);
        CHECK(target->requests == 2);

        change(target);
        spin(0.005);
        CHECK(target->requests == 3 && target->displays == 3);
        change(target);
        spin(0.005);
        CHECK(target->requests == 3);
        spin(0.05);
        CHECK(target->requests == 4 && target->displays == 4);

        spin(0.2);
        [context renderInContext: target->bitmap atTime: CACurrentMediaTime()];
        change(target);
        spin(0.005);
        CHECK(target->requests == 5 && target->displays == 5);

        [context invalidate];
        [context release];
        CGContextRelease(target->bitmap);
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

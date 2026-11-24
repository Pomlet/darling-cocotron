// Copyright (C) 2026 Lubos Dolezel
//
// A layer-backed view that wants -updateLayer keeps the contents and background color it gives
// its layer there: displaying the view replaces neither with a bitmap of its own. A backing layer
// class with its own -display is still asked to display after -updateLayer. No ARC.
#import <AppKit/AppKit.h>
#import <QuartzCore/CALayer.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

static CGImageRef image;
static CGColorRef red;

@interface DisplayingLayer : CALayer {
@public
    unsigned displays;
}
@end

@implementation DisplayingLayer
- (void) display {
    ++displays;
}
@end

@interface UpdatingView : NSView {
@public
    unsigned updates;
    BOOL customLayer;
}
@end

@implementation UpdatingView
- (BOOL) wantsUpdateLayer {
    return YES;
}

- (CALayer *) makeBackingLayer {
    return customLayer ? [DisplayingLayer layer] : [super makeBackingLayer];
}

- (void) updateLayer {
    ++updates;
    [[self layer] setContents: (id) image];
    [[self layer] setBackgroundColor: red];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef bitmap = CGBitmapContextCreate(NULL, 4, 4, 8, 0, rgb, kCGImageAlphaPremultipliedFirst);
        image = CGBitmapContextCreateImage(bitmap);
        CGContextRelease(bitmap);
        CGColorSpaceRelease(rgb);
        red = CGColorCreateGenericRGB(1, 0, 0, 1);

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        UpdatingView *view = [[[UpdatingView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [[window contentView] addSubview: view];
        [view setWantsLayer: YES];
        [view display];
        CHECK(view->updates == 1);
        CHECK([[view layer] contents] == (id) image);
        CHECK(CGColorEqualToColor([[view layer] backgroundColor], red));

        [view setNeedsDisplay: YES];
        [view displayIfNeeded];
        [[view layer] displayIfNeeded];
        CHECK(view->updates == 2 && [[view layer] contents] == (id) image);

        UpdatingView *custom = [[[UpdatingView alloc] initWithFrame: NSMakeRect(50, 50, 50, 50)] autorelease];
        custom->customLayer = YES;
        [[window contentView] addSubview: custom];
        [custom setWantsLayer: YES];
        [custom display];
        DisplayingLayer *layer = (DisplayingLayer *) [custom layer];
        CHECK([layer isKindOfClass: [DisplayingLayer class]] && custom->updates == 1);
        [layer displayIfNeeded];
        CHECK(layer->displays >= 1 && [layer contents] == (id) image);

        [window release];
        CGImageRelease(image);
        CGColorRelease(red);
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

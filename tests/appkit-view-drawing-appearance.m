// Copyright (C) 2026 Lubos Dolezel
//
// A view draws with its effective appearance as the current drawing appearance, its own or the
// one it inherits from its superview, in a window display and in -displayRectIgnoringOpacity:
// inContext:; afterwards the appearance is the one from before. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface RecordingView : NSView {
@public
    NSString *drawnIn;
}
@end

@implementation RecordingView
- (void) drawRect: (NSRect) rect {
    [drawnIn release];
    drawnIn = [[[NSAppearance currentDrawingAppearance] name] copy];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *outside = [[NSAppearance currentDrawingAppearance] name];

        RecordingView *dark = [[[RecordingView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];
        [dark setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
        RecordingView *inner = [[[RecordingView alloc] initWithFrame: NSMakeRect(5, 5, 10, 10)] autorelease];
        [dark addSubview: inner];
        RecordingView *light = [[[RecordingView alloc] initWithFrame: NSMakeRect(20, 20, 10, 10)] autorelease];
        [light setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        [dark addSubview: light];

        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef bitmap = CGBitmapContextCreate(NULL, 40, 40, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(rgb);
        [dark displayRectIgnoringOpacity: [dark bounds]
                               inContext: [NSGraphicsContext graphicsContextWithGraphicsPort: bitmap flipped: NO]];
        CGContextRelease(bitmap);
        CHECK([dark->drawnIn isEqual: NSAppearanceNameDarkAqua]);
        CHECK([inner->drawnIn isEqual: NSAppearanceNameDarkAqua]);
        CHECK([light->drawnIn isEqual: NSAppearanceNameAqua]);
        CHECK([[[NSAppearance currentDrawingAppearance] name] isEqual: outside]);

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 60, 60)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [[window contentView] addSubview: dark];
        inner->drawnIn = nil;
        light->drawnIn = nil;
        [dark display];
        CHECK([inner->drawnIn isEqual: NSAppearanceNameDarkAqua]);
        CHECK([light->drawnIn isEqual: NSAppearanceNameAqua]);
        CHECK([[[NSAppearance currentDrawingAppearance] name] isEqual: outside]);
        [window release];
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

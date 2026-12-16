// Copyright (C) 2026 Lubos Dolezel
// An OpenGL view with an alpha channel that clears to half-transparent green, which shows as green since
// the surface is opaque (kCGLCPSurfaceOpacity 1, the default), with a plain subview that fills red and an opaque one that fills
// half-transparent blue, and next to it a view that copies transparent pixels into the window; appkit-opengl-subview-over-content.sh compares what the window
// system shows with what is expected. The window is opaque, so its transparent pixels show black, and so is
// the blue view, whose backing store has no alpha (CALayer opaque), so it shows over black, not the green. On macOS the windows of a program built
// against the 10.14 SDK or later are composited with Core Animation, so the subview draws over the
// OpenGL content (AppKit release notes for macOS 10.14); for an older SDK the OpenGL surface covers the
// window. Prints "win <title>", then "SDK below" or "SDK above" for where the OpenGL content is expected,
// then "STEP 0" once shown, and stays up for two seconds. Build it a second time with
// -Wl,-sdk_version,13.3 (e.g. guest-cc.sh ... -Wl,-sdk_version,13.3) to cover both cases.
#import <Cocoa/Cocoa.h>
#import <OpenGL/gl.h>
#include <stdio.h>

extern uint32_t dyld_get_program_sdk_version(void);

@interface GreenGL : NSOpenGLView
@end

@implementation GreenGL
- (void)drawRect:(NSRect)dirty
{
    [[self openGLContext] makeCurrentContext];
    glClearColor(0, 1, 0, 0.5);
    glClear(GL_COLOR_BUFFER_BIT);
    [[self openGLContext] flushBuffer];
}
@end

@interface Red : NSView
@end

@interface Transparent : NSView
@end

@implementation Transparent
- (void)drawRect:(NSRect)dirty
{
    [[NSColor clearColor] set];
    NSRectFillUsingOperation(dirty, NSCompositingOperationCopy);
}
@end

@interface HalfBlue : NSView
@end

@implementation HalfBlue
- (BOOL)isOpaque
{
    return YES;
}

- (void)drawRect:(NSRect)dirty
{
    [[NSColor colorWithDeviceRed:0 green:0 blue:1 alpha:0.5] set];
    NSRectFillUsingOperation(dirty, NSCompositingOperationSourceOver);
}
@end

@implementation Red
- (void)drawRect:(NSRect)dirty
{
    [[NSColor colorWithDeviceRed:1 green:0 blue:0 alpha:1] set];
    NSRectFill(dirty);
}
@end

static void spin(double seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event != nil)
            [NSApp sendEvent:event];
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 150)
                                                       styleMask:NSWindowStyleMaskBorderless
                                                         backing:NSBackingStoreBuffered defer:NO];
        [window setTitle:@"opengl-subview"];
        NSRect screen = [[NSScreen mainScreen] frame];
        [window setFrameTopLeftPoint:NSMakePoint(40, NSMaxY(screen) - 30)];

        NSOpenGLPixelFormatAttribute attributes[] = {NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24, NSOpenGLPFAAlphaSize, 8, 0};
        NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes:attributes];
        GreenGL *gl = [[GreenGL alloc] initWithFrame:NSMakeRect(0, 0, 200, 150) pixelFormat:format];
        // 60, 50 from the top left, 80x40.
        [gl addSubview:[[Red alloc] initWithFrame:NSMakeRect(60, 60, 80, 40)]];
        // 150, 110 from the top left, 40x30.
        [gl addSubview:[[HalfBlue alloc] initWithFrame:NSMakeRect(150, 10, 40, 30)]];
        NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 150)];
        [content addSubview:gl];
        [content addSubview:[[Transparent alloc] initWithFrame:NSMakeRect(200, 0, 100, 150)]];
        [window setContentView:content];
        [window orderFront:nil];
        spin(1);
        printf("win opengl-subview %d %d\n", 40, 30);
        printf("SDK %s\n", dyld_get_program_sdk_version() >= 0x000a0e00 ? "below" : "above");
        spin(1);
        printf("STEP 0\n");
        fflush(stdout);
        spin(2);
    }
    return 0;
}

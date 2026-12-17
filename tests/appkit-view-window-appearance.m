// CFLAGS: -framework Foundation -framework AppKit
//
// A view without an appearance of its own inherits its superview's, and the views of a window inherit the
// window's (https://developer.apple.com/documentation/appkit/nsappearancecustomization/effectiveappearance).
// Drawing resolves dynamic colors such as controlTextColor for that appearance.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface TextColorView : NSView {
@public
    CGFloat brightness;
}
@end

@implementation TextColorView
- (void) drawRect: (NSRect) rect {
    NSColor *color = [[NSColor controlTextColor] colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
    brightness = [color redComponent];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: YES];
        [window setReleasedWhenClosed: NO];
        [window setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
        TextColorView *view = [[[TextColorView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [[window contentView] addSubview: view];

        NSString *name = [[view effectiveAppearance] name];
        CHECK([name isEqualToString: NSAppearanceNameDarkAqua], "subview appearance %s", [name UTF8String]);
        name = [[[[window contentView] superview] effectiveAppearance] name];
        CHECK([name isEqualToString: NSAppearanceNameDarkAqua], "root view appearance %s", [name UTF8String]);

        NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
        [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
        CHECK(view->brightness > 0.5, "controlTextColor in a dark window has red %.2f", view->brightness);

        NSView *loose = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
        name = [[loose effectiveAppearance] name];
        CHECK([name isEqualToString: NSAppearanceNameAqua], "view outside a window %s", [name UTF8String]);
        [window close];
        [window release];
    }
    printf(failures ? "FAIL (%d)\n" : "VIEW WINDOW APPEARANCE PASS\n", failures);
    return failures != 0;
}

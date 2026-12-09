// Office hack (docs/app-specific-hacks.md): a plain layer-backed NSView accepts -setBackgroundColor:
// and hands the colour to its layer.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)];
        [view setWantsLayer: YES];

        NSColor *red = [NSColor colorWithSRGBRed: 1 green: 0 blue: 0 alpha: 1];
        BOOL passed = [view respondsToSelector: @selector(setBackgroundColor:)];
        if (passed) {
            [view performSelector: @selector(setBackgroundColor:) withObject: red];
            passed &= [[view performSelector: @selector(backgroundColor)] isEqual: red];
        }

        CGColorRef layerColor = [[view layer] backgroundColor];
        passed &= [view layer] == nil || (layerColor != NULL && CGColorGetAlpha(layerColor) == 1);

        printf("plain view background color: %s\n", passed ? "PASS" : "FAIL");
        return passed ? 0 : 1;
    }
}

// Copyright (C) 2026 Lubos Dolezel
//
// With the main menu shown in the windows, a window whose content view is
// full-size carries the menu strip too. The strip sits above the whole window: the content view,
// the title bar area and its standard buttons start below it. Exits 2 where the desktop shows the
// main menu, which leaves the windows without a strip.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSWindow (Strip)
+ (BOOL) _usesInWindowMenuBar;
- (BOOL) hasMainMenu;
@end

@interface NSMainMenuView : NSView
+ (CGFloat) menuHeight;
@end

static int failures;

#define CHECK(cond, ...)                                           \
    do {                                                           \
        if (!(cond)) {                                             \
            printf("FAIL line %d: ", __LINE__);                    \
            printf(__VA_ARGS__);                                   \
            printf("\n");                                          \
            failures++;                                            \
        }                                                          \
    } while (0)

static NSWindow *makeWindow(NSWindowStyleMask extra) {
    NSWindowStyleMask mask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable | extra;
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                   styleMask: mask
                                                     backing: NSBackingStoreBuffered
                                                       defer: YES];
    [window setReleasedWhenClosed: NO];
    return [window autorelease];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Main"] autorelease];
        [[menu addItemWithTitle: @"File" action: NULL keyEquivalent: @""] setSubmenu: [[[NSMenu alloc] initWithTitle: @"File"] autorelease]];
        [NSApp setMainMenu: menu];

        if (![NSWindow _usesInWindowMenuBar]) {
            printf("SKIP: the desktop shows the main menu\n");
            return 2;
        }

        CGFloat strip = [NSMainMenuView menuHeight];
        NSWindow *plain = makeWindow(0);
        NSWindow *full = makeWindow(NSWindowStyleMaskFullSizeContentView);
        [full setTitlebarAppearsTransparent: YES];

        CHECK([plain hasMainMenu] && [full hasMainMenu], "both titled windows carry the strip");
        CHECK(NSHeight([full frame]) - NSHeight([full contentRectForFrameRect: [full frame]]) >= strip,
              "the frame of the full-size window has room for the strip");

        NSView *frameView = [[full contentView] superview];
        NSRect content = [[full contentView] frame];
        CHECK(NSMaxY(content) == NSMaxY([frameView bounds]) - strip, "the full-size content view ends %g below the top, expected %g",
              NSMaxY([frameView bounds]) - NSMaxY(content), strip);
        CHECK(NSMinY(content) == 0, "the full-size content view reaches the bottom");

        NSRect layout = [full contentLayoutRect];
        CHECK(NSMaxY(layout) <= NSMaxY(content), "the layout rect (top %g) is below the strip (%g)", NSMaxY(layout), NSMaxY(content));

        NSButton *close = [full standardWindowButton: NSWindowCloseButton];
        CHECK(close != nil && [close superview] == frameView, "the close button is in the frame view");
        CHECK(NSMaxY([close frame]) <= NSMaxY(content), "the close button (top %g) is below the strip (%g)", NSMaxY([close frame]),
              NSMaxY(content));
    }
    if (failures) {
        printf("FAIL (%d)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}

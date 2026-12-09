// https://developer.apple.com/documentation/appkit/nsbox/contentview
// The content view of a box is resized as the box resizes. The box is resized here with its own
// autoresizesSubviews turned off, by -setFrameSize:, by -setFrame: and by Auto Layout, and a click in the
// grown area must reach a subview of the content view.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static NSBox *makeBox(NSRect frame) {
    NSBox *box = [[[NSBox alloc] initWithFrame: frame] autorelease];
    [box setBoxType: NSBoxCustom];
    [box setTitlePosition: NSNoTitle];
    [box setAutoresizesSubviews: NO];
    return box;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSBox *box = makeBox(NSMakeRect(0, 0, 100, 80));
        NSView *content = [box contentView];
        NSRect before = [content frame];
        [box setFrameSize: NSMakeSize(150, 120)];
        CHECK(NSEqualPoints([content frame].origin, before.origin));
        CHECK(NSWidth([content frame]) == NSWidth(before) + 50);
        CHECK(NSHeight([content frame]) == NSHeight(before) + 40);

        [box setFrame: NSMakeRect(10, 10, 90, 70)];
        CHECK(NSWidth([content frame]) == NSWidth(before) - 10);
        CHECK(NSHeight([content frame]) == NSHeight(before) - 10);
        CHECK(![box autoresizesSubviews]);

        // A box placed by constraints, whose content view and its subview keep their archived small size.
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *root = [window contentView];
        NSBox *placed = makeBox(NSMakeRect(0, 0, 100, 80));
        [placed setTranslatesAutoresizingMaskIntoConstraints: NO];
        [root addSubview: placed];
        NSView *inner = [placed contentView];
        NSView *row = [[[NSView alloc] initWithFrame: [inner bounds]] autorelease];
        [row setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [inner addSubview: row];
        [NSLayoutConstraint activateConstraints: @[
            [[placed leadingAnchor] constraintEqualToAnchor: [root leadingAnchor]],
            [[placed trailingAnchor] constraintEqualToAnchor: [root trailingAnchor]],
            [[placed topAnchor] constraintEqualToAnchor: [root topAnchor]],
            [[placed bottomAnchor] constraintEqualToAnchor: [root bottomAnchor]],
        ]];
        [window layoutIfNeeded];
        CHECK(NSEqualSizes([placed frame].size, NSMakeSize(400, 300)));
        CHECK(NSWidth([inner frame]) > 300 && NSHeight([inner frame]) > 200);
        NSPoint far = [root convertPoint: NSMakePoint(350, 250) toView: [root superview]];
        CHECK([root hitTest: far] == row);
        [window release];
    }
    if (g_failures) { printf("%d failure(s)\n", g_failures); return 1; }
    printf("ok\n");
    return 0;
}

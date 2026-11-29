// Copyright (C) 2026 Lubos Dolezel
// A titled window's contentLayoutGuide is a layout guide over its content layout rect, owned by the
// frame view; constraints against it place views like constraints against that rect. A window
// without a title bar returns its frame view.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                                        styleMask:NSWindowStyleMaskTitled
                                                          backing:NSBackingStoreBuffered defer:YES];
        NSView *content = [window contentView];
        NSLayoutGuide *guide = [window contentLayoutGuide];
        CHECK([guide isKindOfClass:[NSLayoutGuide class]]);
        CHECK([window contentLayoutGuide] == guide);
        CHECK([guide owningView] == [content superview]);
        CHECK(NSEqualRects([content convertRect:[guide frame] fromView:[guide owningView]], [content bounds]));

        NSView *child = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
        [child setTranslatesAutoresizingMaskIntoConstraints:NO];
        [content addSubview:child];
        [NSLayoutConstraint activateConstraints:@[
            [[child leadingAnchor] constraintEqualToAnchor:[guide leadingAnchor] constant:10],
            [[child trailingAnchor] constraintEqualToAnchor:[guide trailingAnchor] constant:-20],
            [[child topAnchor] constraintEqualToAnchor:[guide topAnchor] constant:5],
            [[child heightAnchor] constraintEqualToConstant:30],
        ]];
        [content layoutSubtreeIfNeeded];
        NSRect frame = [child frame];
        CHECK(NSMinX(frame) == 10 && NSWidth(frame) == 270);
        CHECK(NSHeight(frame) == 30 && NSMaxY(frame) == 195);

        NSWindow *borderless = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
                                                            styleMask:NSWindowStyleMaskBorderless
                                                              backing:NSBackingStoreBuffered defer:YES];
        CHECK([borderless contentLayoutGuide] == [[borderless contentView] superview]);

        [window release];
        [borderless release];
    }
    puts("PASS");
    return 0;
}

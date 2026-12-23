// Copyright (C) 2026 Lubos Dolezel
//
// A window whose style mask has NSWindowStyleMaskFullSizeContentView gives its content view the whole
// window, including the area under the title bar and the toolbar; the toolbar is drawn over the content,
// and the content layout rect excludes it. Constraints to the content view's edges follow the whole content
// view. Toolbar items that share the row of the window's own buttons start after them. A window without that
// mask keeps its content below the toolbar.
// Replacing the content view keeps the toolbar over it.
//
// Build: clang -framework AppKit appkit-window-full-size-content-under-toolbar.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface ItemDelegate : NSObject <NSToolbarDelegate>
@end

@implementation ItemDelegate
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return @[ @"item" ];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return @[ @"item" ];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier
    willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:identifier] autorelease];
    [item setView:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 80, 30)] autorelease]];
    return item;
}
@end

static NSWindow *makeWindow(NSWindowStyleMask extra, ItemDelegate *delegate) {
    // Without a delegate the window gets no toolbar.
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable | extra
                                                     backing:NSBackingStoreBuffered
                                                       defer:YES];
    [window setReleasedWhenClosed:NO];

    if (delegate == nil)
        return [window autorelease];

    NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier:@"t"] autorelease];
    [toolbar setDelegate:delegate];
    [window setToolbar:toolbar];
    return [window autorelease];
}

static NSView *toolbarView(NSWindow *window) {
    NSView *frameView = [[window contentView] superview];
    for (NSView *view in [frameView subviews])
        if ([view isKindOfClass:NSClassFromString(@"NSToolbarView")])
            return view;
    return nil;
}

// Whether a comes after b among their superview's subviews, so it is drawn over b.
static BOOL isAbove(NSView *a, NSView *b) {
    NSArray *subviews = [[a superview] subviews];
    return [b superview] == [a superview] && [subviews indexOfObject:a] > [subviews indexOfObject:b];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        ItemDelegate *delegate = [[[ItemDelegate alloc] init] autorelease];

        NSWindow *full = makeWindow(NSWindowStyleMaskFullSizeContentView, delegate);
        NSView *bar = toolbarView(full);
        CHECK(bar != nil && NSHeight([bar frame]) > 0);

        NSWindow *bare = makeWindow(NSWindowStyleMaskFullSizeContentView, nil);
        NSRect content = [[full contentView] frame];
        CHECK(NSEqualRects(content, [[bare contentView] frame]));
        CHECK(NSEqualSizes([full frame].size, [bare frame].size));
        CHECK(NSMaxY(content) >= NSMaxY([bar frame]));
        CHECK(isAbove(bar, [full contentView]));
        CHECK(NSMaxY([full contentLayoutRect]) <= NSMinY([bar frame]));
        CHECK(NSEqualRects([full contentRectForFrameRect:[full frame]], [bare contentRectForFrameRect:[bare frame]]));

        // Constraints to the content view's edges give the whole content view, not the layout rect.
        NSView *child = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
        [child setTranslatesAutoresizingMaskIntoConstraints:NO];
        NSView *contentView = [full contentView];
        [contentView addSubview:child];
        [NSLayoutConstraint activateConstraints:@[
            [[child topAnchor] constraintEqualToAnchor:[contentView topAnchor]],
            [[child bottomAnchor] constraintEqualToAnchor:[contentView bottomAnchor]],
            [[child leadingAnchor] constraintEqualToAnchor:[contentView leadingAnchor]],
            [[child trailingAnchor] constraintEqualToAnchor:[contentView trailingAnchor]],
        ]];
        [[contentView superview] layoutSubtreeIfNeeded];
        CHECK(NSEqualSizes([child frame].size, content.size));

        [full setContentView:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease]];
        CHECK(NSHeight([[full contentView] frame]) == NSHeight(content));
        CHECK(isAbove(bar, [full contentView]));

        // With a transparent title bar the window shows its own buttons in the toolbar's row; the items start
        // after them.
        NSWindow *unified = makeWindow(NSWindowStyleMaskFullSizeContentView, delegate);
        [unified setTitlebarAppearsTransparent:YES];
        NSButton *zoom = [unified standardWindowButton:NSWindowZoomButton];
        NSView *itemView = [[[[unified toolbar] items] objectAtIndex:0] view];
        CHECK([zoom superview] == [toolbarView(unified) superview]);
        CHECK(NSMinX([itemView convertRect:[itemView bounds] toView:nil]) >= NSMaxX([zoom frame]));

        NSWindow *plain = makeWindow(0, delegate);
        bar = toolbarView(plain);
        CHECK(bar != nil);
        CHECK(NSMaxY([[plain contentView] frame]) <= NSMinY([bar frame]));
    }
    if (failures) {
        printf("%d FAILED\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}

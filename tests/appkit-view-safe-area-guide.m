// Copyright (C) 2026 Lubos Dolezel
//
// A view's safeAreaLayoutGuide is one guide per view, owned by the view, and constraints to it
// place views inside -safeAreaRect, also after the additional safe area insets change. No ARC, no
// display server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

static void pin(NSView *child, NSLayoutGuide *guide) {
    [[[child leadingAnchor] constraintEqualToAnchor: [guide leadingAnchor]] setActive: YES];
    [[[child trailingAnchor] constraintEqualToAnchor: [guide trailingAnchor]] setActive: YES];
    [[[child topAnchor] constraintEqualToAnchor: [guide topAnchor]] setActive: YES];
    [[[child bottomAnchor] constraintEqualToAnchor: [guide bottomAnchor]] setActive: YES];
}

int main(void) {
    @autoreleasepool {
        NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        NSLayoutGuide *guide = [root safeAreaLayoutGuide];
        CHECK(guide != nil && [root safeAreaLayoutGuide] == guide);
        CHECK([guide owningView] == root);
        CHECK(NSEqualRects([guide frame], [root bounds]));

        NSView *child = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [child setTranslatesAutoresizingMaskIntoConstraints: NO];
        [root addSubview: child];
        pin(child, guide);
        [root layoutSubtreeIfNeeded];
        CHECK(NSEqualRects([child frame], NSMakeRect(0, 0, 200, 100)));

        // top, left, bottom, right; root is not flipped, so the bottom inset is at the origin
        [root setAdditionalSafeAreaInsets: NSEdgeInsetsMake(10, 20, 5, 30)];
        CHECK(NSEqualRects([guide frame], NSMakeRect(20, 5, 150, 85)));
        [root layoutSubtreeIfNeeded];
        CHECK(NSEqualRects([child frame], NSMakeRect(20, 5, 150, 85)));
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

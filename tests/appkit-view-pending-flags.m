// Copyright (C) 2026 Lubos Dolezel
//
// Setting needsLayout or needsUpdateConstraints to NO leaves pending work in place, on the view
// itself and on its superview; the layout pass clears the flags. Asking for a constraint update
// does not mark the view for layout. Observed on macOS (Pomlet
// tests/appkit/PendingFlags.m). No ARC, no display server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

int main(void) {
    @autoreleasepool {
        NSView *root = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        NSView *child = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [root addSubview: child];
        [root updateConstraintsForSubtreeIfNeeded];
        [root layoutSubtreeIfNeeded];
        CHECK(![child needsLayout] && ![child needsUpdateConstraints]);

        [child setNeedsLayout: YES];
        [child setNeedsLayout: NO];
        [root setNeedsLayout: NO];
        CHECK([child needsLayout]);
        [child layoutSubtreeIfNeeded];
        CHECK(![child needsLayout]);

        [child setNeedsUpdateConstraints: YES];
        [child setNeedsUpdateConstraints: NO];
        [root setNeedsUpdateConstraints: NO];
        CHECK([child needsUpdateConstraints]);
        CHECK(![child needsLayout] && ![root needsLayout] && ![root needsUpdateConstraints]);
        [child updateConstraintsForSubtreeIfNeeded];
        CHECK(![child needsUpdateConstraints]);

        // The constraint update is still applied by the next layout pass.
        [child setNeedsUpdateConstraints: YES];
        [root layoutSubtreeIfNeeded];
        CHECK(![child needsUpdateConstraints] && ![child needsLayout]);
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

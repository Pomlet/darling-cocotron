// Copyright (C) 2026 Lubos Dolezel
// Pomlet guest test: activating constraints does not mark a view for a constraint update,
// so a view whose -updateConstraints calls super and then replaces its constraints is updated once
// per request, and an idle window's layout pass does nothing. The new constraints still lay out.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface RebuildingView : NSView
@property int updates;
@property CGFloat width;
@property (retain) NSArray *installed;
@end

@implementation RebuildingView
- (void) updateConstraints {
    [super updateConstraints];
    [self setUpdates: [self updates] + 1];
    [NSLayoutConstraint deactivateConstraints: [self installed] ?: @[]];
    [self setInstalled: @[[[self widthAnchor] constraintEqualToConstant: [self width]],
                          [[self heightAnchor] constraintEqualToConstant: 20],
                          [[self leftAnchor] constraintEqualToAnchor: [[self superview] leftAnchor]],
                          [[self topAnchor] constraintEqualToAnchor: [[self superview] topAnchor]]]];
    [NSLayoutConstraint activateConstraints: [self installed]];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100)
            styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO] autorelease];
        NSView *content = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
        [window setContentView: content];
        RebuildingView *view = [[[RebuildingView alloc] initWithFrame: NSZeroRect] autorelease];
        [view setTranslatesAutoresizingMaskIntoConstraints: NO];
        [view setWidth: 100];
        [content addSubview: view];

        // A new view starts with a pending constraint update. Evidence: macOS (Pomlet tests/appkit/IntrinsicSizeCache.m).
        [content layoutSubtreeIfNeeded];
        CHECK([view updates] == 1);
        [view setUpdates: 0];

        NSLayoutConstraint *probe = [[view widthAnchor] constraintGreaterThanOrEqualToConstant: 1];
        [probe setActive: YES];
        CHECK(![view needsUpdateConstraints]);
        [probe setActive: NO];
        CHECK(![view needsUpdateConstraints]);

        [view setNeedsUpdateConstraints: YES];
        [content layoutSubtreeIfNeeded];
        CHECK([view updates] == 1);
        CHECK(![view needsUpdateConstraints]);
        CHECK([view frame].size.width == 100);

        [content layoutSubtreeIfNeeded];
        [window displayIfNeeded];
        [content layoutSubtreeIfNeeded];
        CHECK([view updates] == 1);

        [view setWidth: 150];
        [view setNeedsUpdateConstraints: YES];
        [content layoutSubtreeIfNeeded];
        CHECK([view updates] == 2);
        CHECK([view frame].size.width == 150);
    }
    if (failures == 0) printf("PASS\n");
    return failures != 0;
}

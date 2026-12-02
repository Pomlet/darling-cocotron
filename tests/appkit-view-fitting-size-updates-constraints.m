// Copyright (C) 2026 Lubos Dolezel
//
// The fitting size of a view that waits for a constraint update includes the constraints its
// -updateConstraints installs: a stack view that was never laid out measures its views. Observed
// on macOS (Pomlet tests/appkit/StackVerticalEqualSpacing.m). No ARC, no display server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface SizingView : NSView {
@public
    NSView *_child;
    BOOL _installed;
}
@end

@implementation SizingView
- (void) updateConstraints {
    if (!_installed) {
        _installed = YES;
        [NSLayoutConstraint activateConstraints: @[
            [[_child leadingAnchor] constraintEqualToAnchor: [self leadingAnchor]],
            [[_child trailingAnchor] constraintEqualToAnchor: [self trailingAnchor]],
            [[_child topAnchor] constraintEqualToAnchor: [self topAnchor]],
            [[_child bottomAnchor] constraintEqualToAnchor: [self bottomAnchor]],
            [[_child widthAnchor] constraintEqualToConstant: 40],
            [[_child heightAnchor] constraintEqualToConstant: 30]]];
    }
    [super updateConstraints];
}
@end

int main(void) {
    @autoreleasepool {
        SizingView *view = [[[SizingView alloc] initWithFrame: NSZeroRect] autorelease];
        view->_child = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [view->_child setTranslatesAutoresizingMaskIntoConstraints: NO];
        [view addSubview: view->_child];
        [view setNeedsUpdateConstraints: YES];

        NSSize fitting = [view fittingSize];
        CHECK(view->_installed);
        CHECK(![view needsUpdateConstraints]);
        CHECK(NSEqualSizes(fitting, NSMakeSize(40, 30)));
        CHECK(NSEqualSizes([view frame].size, NSZeroSize));
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

// Copyright (C) 2026 Lubos Dolezel
// Pomlet guest test: a higher-priority optional constraint that can never be met keeps
// its meaning over many layout passes. Priorities are met in order: a lower priority never at the
// expense of a higher one, however many lower constraints pull the other way. The layout engine
// keeps an incremental solver for such layouts (Office's dialogs); its results must stay the ones
// of a solve by priority while unrelated inputs, and the unmet amount, change.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSView *pinnedView(NSView *root, CGFloat top) {
    NSView *view = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    [root addSubview: view];
    [NSLayoutConstraint activateConstraints: @[
        [[view leadingAnchor] constraintEqualToAnchor: [root leadingAnchor]],
        [[view topAnchor] constraintEqualToAnchor: [root topAnchor] constant: top],
        [[view heightAnchor] constraintEqualToConstant: 10],
        [[view trailingAnchor] constraintLessThanOrEqualToAnchor: [root trailingAnchor]]]];
    return view;
}

static void wants(NSView *view, CGFloat width, NSLayoutPriority priority) {
    NSLayoutConstraint *constraint = [[view widthAnchor] constraintEqualToConstant: width];
    [constraint setPriority: priority];
    [constraint setActive: YES];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];

        // Weighed by priority, four 250s outweigh one 750; by priority they cannot move it.
        NSView *outweighed = pinnedView(root, 0);
        wants(outweighed, 400, 750);
        for (int i = 0; i < 4; ++i) wants(outweighed, 0, 250);

        // Here weighing gives the same result.
        NSView *agreeing = pinnedView(root, 20);
        wants(agreeing, 400, 750);
        wants(agreeing, 0, 250);

        NSView *moving = pinnedView(root, 40);
        NSLayoutConstraint *movingWidth = [[moving widthAnchor] constraintEqualToConstant: 10];
        [movingWidth setActive: YES];

        [root layoutSubtreeIfNeeded];
        CHECK([outweighed frame].size.width == 300);
        CHECK([agreeing frame].size.width == 300);

        int wrong = 0;
        for (int pass = 1; pass <= 150; ++pass) {
            [movingWidth setConstant: 10 + pass];
            if (pass == 100) [root setFrameSize: NSMakeSize(250, 200)];
            [root layoutSubtreeIfNeeded];
            CGFloat width = pass < 100 ? 300 : 250;
            if ([outweighed frame].size.width != width || [agreeing frame].size.width != width ||
                [moving frame].size.width != 10 + pass) {
                if (wrong++ == 0)
                    printf("pass %d: outweighed %g agreeing %g moving %g\n", pass, [outweighed frame].size.width,
                           [agreeing frame].size.width, [moving frame].size.width);
            }
        }
        CHECK(wrong == 0);
    }
    if (failures == 0) printf("PASS\n");
    return failures != 0;
}

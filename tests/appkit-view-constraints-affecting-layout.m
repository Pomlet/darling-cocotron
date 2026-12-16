// Copyright (C) 2026 Lubos Dolezel
// -[NSView constraintsAffectingLayoutForOrientation:] returns the constraints that place the view on the given axis,
// wherever they are installed (the view or an ancestor), and none of the other axis
// (https://developer.apple.com/documentation/appkit/nsview/constraintsaffectinglayout(for:)).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;

#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 200)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)];
        [window setContentView:host];
        NSView *view = [[NSView alloc] initWithFrame:NSZeroRect];
        NSView *other = [[NSView alloc] initWithFrame:NSZeroRect];

        [view setTranslatesAutoresizingMaskIntoConstraints:NO];
        [other setTranslatesAutoresizingMaskIntoConstraints:NO];
        [host addSubview:view];
        [host addSubview:other];
        NSLayoutConstraint *leading = [[view leadingAnchor] constraintEqualToAnchor:[host leadingAnchor] constant:10];
        NSLayoutConstraint *top = [[view topAnchor] constraintEqualToAnchor:[host topAnchor] constant:5];
        NSLayoutConstraint *width = [[view widthAnchor] constraintEqualToConstant:50];
        NSLayoutConstraint *height = [[view heightAnchor] constraintEqualToConstant:20];
        NSLayoutConstraint *after = [[other leadingAnchor] constraintEqualToAnchor:[view trailingAnchor] constant:8];
        NSLayoutConstraint *unrelated = [[other topAnchor] constraintEqualToAnchor:[host topAnchor]];
        [NSLayoutConstraint activateConstraints:@[leading, top, width, height, after, unrelated]];
        [window layoutIfNeeded];

        NSArray *horizontal = [view constraintsAffectingLayoutForOrientation:NSLayoutConstraintOrientationHorizontal];
        NSArray *vertical = [view constraintsAffectingLayoutForOrientation:NSLayoutConstraintOrientationVertical];

        CHECK([horizontal containsObject:leading]);
        CHECK([horizontal containsObject:width]);
        CHECK([horizontal containsObject:after]);
        CHECK(![horizontal containsObject:top]);
        CHECK(![horizontal containsObject:height]);
        CHECK(![horizontal containsObject:unrelated]);

        CHECK([vertical containsObject:top]);
        CHECK([vertical containsObject:height]);
        CHECK(![vertical containsObject:leading]);
        CHECK(![vertical containsObject:after]);
        CHECK(![vertical containsObject:unrelated]);

        [after setActive:NO];
        CHECK(![[view constraintsAffectingLayoutForOrientation:NSLayoutConstraintOrientationHorizontal]
                containsObject:after]);

        printf("%s\n", g_failures == 0 ? "PASS" : "FAIL");
        return g_failures != 0;
    }
}

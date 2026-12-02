// Copyright (C) 2026 Lubos Dolezel
//
// Every setting and membership change of a stack view asks for a constraint update and a layout
// pass, even one that changes nothing. Turning the stack view turns its alignment, and moving a
// view within it keeps the view's visibility priority. A stack view made by stackViewWithViews:
// is placed by constraints. Observed on macOS (Pomlet tests/appkit/StackMembership.m). No ARC, no
// display server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

static void settle(NSStackView *stack) {
    [stack layoutSubtreeIfNeeded];
    CHECK(![stack needsUpdateConstraints] && ![stack needsLayout]);
}

static BOOL pending(NSStackView *stack) {
    return [stack needsUpdateConstraints] && [stack needsLayout];
}

static NSView *box(void) {
    return [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 30, 20)] autorelease];
}

static void test_settings(void) {
    NSStackView *stack = [[[NSStackView alloc] initWithFrame: NSMakeRect(0, 0, 200, 50)] autorelease];

    [stack addArrangedSubview: box()];
    settle(stack); [stack setSpacing: [stack spacing]]; CHECK(pending(stack));
    settle(stack); [stack setSpacing: 9]; CHECK(pending(stack));
    settle(stack); [stack setDistribution: [stack distribution]]; CHECK(pending(stack));
    settle(stack); [stack setDetachesHiddenViews: [stack detachesHiddenViews]]; CHECK(pending(stack));
    settle(stack); [stack setAlignment: NSLayoutAttributeCenterY]; CHECK(pending(stack));
    settle(stack); [stack setEdgeInsets: [stack edgeInsets]]; CHECK(pending(stack));
    settle(stack); [stack setOrientation: NSUserInterfaceLayoutOrientationHorizontal]; CHECK(pending(stack));

    NSLayoutAttribute horizontal[] = { NSLayoutAttributeTop, NSLayoutAttributeBottom, NSLayoutAttributeCenterY,
                                       NSLayoutAttributeFirstBaseline, NSLayoutAttributeLastBaseline };
    NSLayoutAttribute vertical[] = { NSLayoutAttributeLeading, NSLayoutAttributeTrailing, NSLayoutAttributeCenterX,
                                     NSLayoutAttributeFirstBaseline, NSLayoutAttributeLastBaseline };
    unsigned i;

    for (i = 0; i < 5; i++) {
        [stack setAlignment: horizontal[i]];
        [stack setOrientation: NSUserInterfaceLayoutOrientationVertical];
        CHECK([stack alignment] == vertical[i]);
        [stack setOrientation: NSUserInterfaceLayoutOrientationHorizontal];
        CHECK([stack alignment] == horizontal[i]);
    }
}

static void test_membership(void) {
    NSStackView *stack = [[[NSStackView alloc] initWithFrame: NSMakeRect(0, 0, 200, 50)] autorelease];
    NSStackView *other = [[[NSStackView alloc] initWithFrame: NSMakeRect(0, 0, 200, 50)] autorelease];
    NSView *a = box(), *b = box(), *c = box();

    settle(stack); [stack addArrangedSubview: a]; CHECK(pending(stack));
    settle(stack); [stack addView: b inGravity: NSStackViewGravityCenter]; CHECK(pending(stack));
    settle(stack); [stack insertArrangedSubview: c atIndex: 0]; CHECK(pending(stack));
    settle(stack); [stack removeArrangedSubview: c]; CHECK(pending(stack));
    [stack addArrangedSubview: c];
    settle(stack); [a removeFromSuperview]; CHECK(pending(stack));

    settle(stack);
    settle(other);
    [other addArrangedSubview: c];
    CHECK(pending(stack) && pending(other));
    CHECK([[stack views] isEqualToArray: @[ b ]] && [[other views] isEqualToArray: @[ c ]]);

    settle(stack); [stack removeView: b]; CHECK(pending(stack) && [b superview] == nil);

    NSView *g = box();

    [stack addArrangedSubview: g];
    settle(stack);
    [stack setVisibilityPriority: 123 forView: g];
    CHECK(pending(stack));
    [stack addView: g inGravity: NSStackViewGravityCenter];
    CHECK([stack visibilityPriorityForView: g] == 123);
    [stack removeArrangedSubview: g];
    [stack addArrangedSubview: g];
    CHECK([stack visibilityPriorityForView: g] == NSStackViewVisibilityPriorityMustHold);
    [stack setVisibilityPriority: 456 forView: g];
    [g removeFromSuperview];
    [stack addArrangedSubview: g];
    CHECK([stack visibilityPriorityForView: g] == NSStackViewVisibilityPriorityMustHold);
}

static void test_factory(void) {
    NSView *view = box();
    NSStackView *stack = [NSStackView stackViewWithViews: @[ view ]];

    CHECK(![stack translatesAutoresizingMaskIntoConstraints]);
    CHECK([[stack arrangedSubviews] isEqualToArray: @[ view ]]);
}

int main(void) {
    @autoreleasepool {
        test_factory();
        test_settings();
        test_membership();
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

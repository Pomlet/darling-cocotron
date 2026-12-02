// Copyright (C) 2026 Lubos Dolezel
//
// In programs built with the 10.11 SDK or later, a stack view that detaches hidden views detaches
// them by hiding them: they stay subviews and arranged subviews, and a priority of not visible
// hides the view. Only a change of what is detached asks the stack view for a constraint update.
// Observed on macOS (Pomlet tests/appkit/StackHiddenState.m and StackVisibilityPriority.m); the
// AppKit 10.11 release notes describe the hiding. No ARC, no display server.
#import <AppKit/AppKit.h>
#include <stdint.h>
#include <stdio.h>

extern uint32_t dyld_get_program_sdk_version(void);

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface CountingView : NSView {
@public
    int _hides;
}
@end

@implementation CountingView
- (void) setHidden: (BOOL) flag {
    if (flag)
        _hides++;
    [super setHidden: flag];
}
@end

static CountingView *box(void) {
    return [[[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 30, 20)] autorelease];
}

static void settle(NSStackView *stack) {
    [stack layoutSubtreeIfNeeded];
    CHECK(![stack needsUpdateConstraints] && ![stack needsLayout]);
}

static BOOL onlyUpdatePending(NSStackView *stack) {
    return [stack needsUpdateConstraints] && ![stack needsLayout];
}

static BOOL clean(NSStackView *stack) {
    return ![stack needsUpdateConstraints] && ![stack needsLayout];
}

static void test_hidden_views(void) {
    CountingView *a = box(), *b = box(), *plain = box();
    NSStackView *stack = [NSStackView stackViewWithViews: @[ a, b ]];

    [stack addSubview: plain];
    CHECK([stack detachesHiddenViews]);
    settle(stack);

    [a setHidden: YES];
    CHECK([[stack detachedViews] isEqualToArray: @[ a ]]);
    CHECK([[stack arrangedSubviews] isEqualToArray: (@[ a, b ])]);
    CHECK([a superview] == stack && [[stack subviews] count] == 3);
    CHECK(onlyUpdatePending(stack));

    settle(stack);
    [a setHidden: YES];
    CHECK(clean(stack));
    [plain setHidden: YES];
    CHECK(clean(stack));

    [a setHidden: NO];
    CHECK([[stack detachedViews] count] == 0 && ![a isHidden]);
    CHECK(onlyUpdatePending(stack));

    [a setHidden: YES];
    [a removeFromSuperview];
    CHECK([[stack views] isEqualToArray: @[ b ]] && [[stack arrangedSubviews] isEqualToArray: @[ b ]]);

    NSStackView *keeping = [NSStackView stackViewWithViews: @[ box(), box() ]];
    NSView *first = [[keeping arrangedSubviews] objectAtIndex: 0];

    [keeping setDetachesHiddenViews: NO];
    settle(keeping);
    [first setHidden: YES];
    CHECK(clean(keeping));
    CHECK([first superview] == keeping && [[keeping detachedViews] count] == 0);
}

static void test_visibility_priority(void) {
    CountingView *a = box(), *b = box();
    NSStackView *stack = [NSStackView stackViewWithViews: @[ a, b ]];

    settle(stack);
    [stack setVisibilityPriority: NSStackViewVisibilityPriorityNotVisible forView: b];
    CHECK(b->_hides == 1 && [b isHidden] && [b superview] == stack);
    CHECK([[stack arrangedSubviews] count] == 2 && [[stack views] count] == 2);
    CHECK([[stack detachedViews] isEqualToArray: @[ b ]]);
    CHECK([stack visibilityPriorityForView: b] == NSStackViewVisibilityPriorityNotVisible);
    CHECK(onlyUpdatePending(stack));

    settle(stack);
    [stack setVisibilityPriority: NSStackViewVisibilityPriorityNotVisible forView: b];
    CHECK(b->_hides == 1 && clean(stack));

    [stack setVisibilityPriority: 890 forView: b];
    CHECK(![b isHidden] && [[stack detachedViews] count] == 0);
    CHECK([stack visibilityPriorityForView: b] == 890);
    CHECK(onlyUpdatePending(stack));

    [b setHidden: YES];
    CHECK([stack visibilityPriorityForView: b] == NSStackViewVisibilityPriorityNotVisible);
    [b setHidden: NO];
    CHECK([stack visibilityPriorityForView: b] == 890);

    [stack setVisibilityPriority: NSStackViewVisibilityPriorityNotVisible forView: b];
    [b setHidden: NO];
    CHECK([stack visibilityPriorityForView: b] == NSStackViewVisibilityPriorityMustHold);
}

int main(void) {
    if (dyld_get_program_sdk_version() < 0x000a0b00) {
        puts("SKIP: built with an SDK older than 10.11");
        return 0;
    }
    @autoreleasepool {
        test_hidden_views();
        test_visibility_priority();
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

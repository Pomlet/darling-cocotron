// Copyright (C) 2026 Lubos Dolezel
//
// Setting a button's image (or another of the same size), image position or border to what it already is
// leaves its intrinsic size alone, and a stack view whose arranged views' sizes stay keeps its constraints
// when it updates them. Either change would be new input for the window's layout. A size that does change
// still moves the views.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...)                                           \
    do {                                                           \
        if (!(cond)) {                                             \
            printf("FAIL line %d: ", __LINE__);                    \
            printf(__VA_ARGS__);                                   \
            printf("\n");                                          \
            failures++;                                            \
        }                                                          \
    } while (0)

@interface CountingButton : NSButton {
@public
    int invalidations;
}
@end

@implementation CountingButton
- (void)invalidateIntrinsicContentSize
{
    invalidations++;
    [super invalidateIntrinsicContentSize];
}
@end

static void test_button_setters(void)
{
    CountingButton *button = [[[CountingButton alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)] autorelease];
    NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] autorelease];

    [button setImage:image];
    [button setImagePosition:NSImageLeft];
    [button setBordered:YES];
    button->invalidations = 0;

    [button setImage:image];
    [button setImage:[[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] autorelease]];
    [button setImagePosition:NSImageLeft];
    [button setBordered:YES];
    CHECK(button->invalidations == 0, "unchanged values invalidated %d times", button->invalidations);

    [button setImagePosition:NSImageRight];
    CHECK(button->invalidations == 1, "a new image position invalidated %d times", button->invalidations);
    [button setImage:[[[NSImage alloc] initWithSize:NSMakeSize(20, 20)] autorelease]];
    CHECK(button->invalidations == 2, "a new image invalidated %d times", button->invalidations - 1);
    [button setBordered:NO];
    CHECK(button->invalidations == 3, "a new border invalidated %d times", button->invalidations - 2);
}

static void test_stack_keeps_constraints(void)
{
    NSView *host = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 100)] autorelease];
    NSStackView *stack = [[[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 400, 100)] autorelease];
    NSButton *a = [NSButton buttonWithTitle:@"One" target:nil action:NULL];
    NSButton *b = [NSButton buttonWithTitle:@"Two" target:nil action:NULL];

    [host addSubview:stack];
    [stack setTranslatesAutoresizingMaskIntoConstraints:NO];
    [host addConstraints:@[
        [NSLayoutConstraint constraintWithItem:stack attribute:NSLayoutAttributeLeft relatedBy:NSLayoutRelationEqual
                                        toItem:host attribute:NSLayoutAttributeLeft multiplier:1 constant:0],
        [NSLayoutConstraint constraintWithItem:stack attribute:NSLayoutAttributeTop relatedBy:NSLayoutRelationEqual
                                        toItem:host attribute:NSLayoutAttributeTop multiplier:1 constant:0],
    ]];
    [stack addArrangedSubview:a];
    [stack addArrangedSubview:b];
    [host layoutSubtreeIfNeeded];

    NSArray *before = [[stack constraints] copy];
    NSRect frame = [b frame];

    [a invalidateIntrinsicContentSize];
    [host layoutSubtreeIfNeeded];
    CHECK([[stack constraints] isEqualToArray:before], "the stack view replaced its constraints");
    CHECK(NSEqualRects([b frame], frame), "the second view moved");

    [b setTitle:@"A much longer title"];
    [host layoutSubtreeIfNeeded];
    CHECK(NSWidth([b frame]) > NSWidth(frame), "the second view stayed %g wide", NSWidth([b frame]));
    [before release];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_button_setters();
        test_stack_keeps_constraints();
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}

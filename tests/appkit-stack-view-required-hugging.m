// Copyright (C) 2026 Lubos Dolezel
//
// A stack view that Auto Layout places and that hugs its views at the required
// priority makes them fill it on both axes, against their own content hugging. Evidence: macOS row
// priorities in Pomlet's StackGeneratedConstraints fixture (native oracle).
#import <AppKit/AppKit.h>
#include <math.h>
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

@interface Box : NSView {
    NSSize _size;
}
@end

@implementation Box
- (instancetype)initWithWidth:(CGFloat)w height:(CGFloat)h
{
    if ((self = [super initWithFrame:NSMakeRect(0, 0, w, h)]))
        _size = NSMakeSize(w, h);
    return self;
}
- (NSSize)intrinsicContentSize { return _size; }
@end

static void expectFrame(NSView *view, NSRect expected, const char *what)
{
    NSRect f = [view frame];
    CHECK(NSEqualRects(f, expected), "%s is {%g,%g,%g,%g}, expected {%g,%g,%g,%g}", what,
          f.origin.x, f.origin.y, f.size.width, f.size.height,
          expected.origin.x, expected.origin.y, expected.size.width, expected.size.height);
}

static void test_required_hugging(BOOL mainAxisToo)
{
    NSView *host = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 500, 500)] autorelease];
    NSStackView *stack = [[[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
    NSView *plain = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 40)] autorelease];
    Box *box = [[[Box alloc] initWithWidth:40 height:20] autorelease];

    [host addSubview:stack];
    [stack setTranslatesAutoresizingMaskIntoConstraints:NO];
    [host addConstraints:@[
        [NSLayoutConstraint constraintWithItem:stack attribute:NSLayoutAttributeLeft relatedBy:NSLayoutRelationEqual
                                        toItem:host attribute:NSLayoutAttributeLeft multiplier:1 constant:0],
        [NSLayoutConstraint constraintWithItem:stack attribute:NSLayoutAttributeBottom relatedBy:NSLayoutRelationEqual
                                        toItem:host attribute:NSLayoutAttributeBottom multiplier:1 constant:0],
        [NSLayoutConstraint constraintWithItem:stack attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual
                                        toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:300],
        [NSLayoutConstraint constraintWithItem:stack attribute:NSLayoutAttributeHeight relatedBy:NSLayoutRelationEqual
                                        toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:200],
    ]];
    [stack setOrientation:NSUserInterfaceLayoutOrientationVertical];
    [stack setSpacing:8];
    [stack setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    if (mainAxisToo)
        [stack setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];
    [stack addView:plain inGravity:NSStackViewGravityTop];
    [stack addView:box inGravity:NSStackViewGravityTop];
    [host layoutSubtreeIfNeeded];

    CHECK(NSWidth([plain frame]) == 300 && NSMinX([plain frame]) == 0, "required cross hugging stretches a view without a width");
    CHECK(NSWidth([box frame]) == 300 && NSMinX([box frame]) == 0, "required cross hugging stretches a view that hugs its width");
    if (mainAxisToo) {
        expectFrame(plain, NSMakeRect(0, 28, 300, 172), "the view without a height");
        expectFrame(box, NSMakeRect(0, 0, 300, 20), "the hugging view");
    } else {
        CHECK(NSMaxY([plain frame]) == 200 && NSHeight([box frame]) == 20, "views stay at the top gravity area");
    }
}

// The center area does not size the stack view: a view in it stretches, and the stack view keeps
// the height it is asked for at the window's stay-put priority.
static void test_center_area_does_not_size_the_stack(void)
{
    NSView *host = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 500, 500)] autorelease];
    NSStackView *stack = [[[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
    NSView *plain = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 40)] autorelease];
    Box *box = [[[Box alloc] initWithWidth:40 height:20] autorelease];
    NSLayoutConstraint *height = [NSLayoutConstraint constraintWithItem:stack attribute:NSLayoutAttributeHeight
                                                              relatedBy:NSLayoutRelationEqual toItem:nil
                                                              attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:200];

    [height setPriority:NSLayoutPriorityWindowSizeStayPut];
    [host addSubview:stack];
    [stack setTranslatesAutoresizingMaskIntoConstraints:NO];
    [host addConstraints:@[
        [NSLayoutConstraint constraintWithItem:stack attribute:NSLayoutAttributeLeft relatedBy:NSLayoutRelationEqual
                                        toItem:host attribute:NSLayoutAttributeLeft multiplier:1 constant:0],
        [NSLayoutConstraint constraintWithItem:stack attribute:NSLayoutAttributeBottom relatedBy:NSLayoutRelationEqual
                                        toItem:host attribute:NSLayoutAttributeBottom multiplier:1 constant:0],
        [NSLayoutConstraint constraintWithItem:stack attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual
                                        toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:300],
        height,
    ]];
    [stack setOrientation:NSUserInterfaceLayoutOrientationVertical];
    [stack setSpacing:8];
    [stack setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [stack setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];
    [stack addView:box inGravity:NSStackViewGravityTop];
    [stack addView:plain inGravity:NSStackViewGravityCenter];
    [host layoutSubtreeIfNeeded];

    CHECK(NSHeight([stack frame]) == 200, "the stack view is %g high, expected 200", NSHeight([stack frame]));
    expectFrame(box, NSMakeRect(0, 180, 300, 20), "the top view");
    expectFrame(plain, NSMakeRect(0, 0, 300, 172), "the center view");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_required_hugging(NO);
        test_required_hugging(YES);
        test_center_area_does_not_size_the_stack();
    }
    if (failures) {
        printf("FAIL (%d)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}

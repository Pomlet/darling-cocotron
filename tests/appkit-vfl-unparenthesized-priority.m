// Copyright (C) 2026 Lubos Dolezel
// QUIRK test: the visual format parser accepts a priority after an
// unparenthesized connection number or metric ("-8@500-"); see the QUIRK
// comment in CoreAutoLayout/NSLayoutConstraint.m.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL: %s (line %d)\n", #cond, __LINE__); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSView *superview = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
        NSView *a = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        NSView *b = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [superview addSubview: a];
        [superview addSubview: b];
        NSDictionary *views = @{ @"a": a, @"b": b };

        NSArray *cs = [NSLayoutConstraint constraintsWithVisualFormat: @"[a]-8@500-[b]"
                                                              options: 0 metrics: nil views: views];
        CHECK([cs count] == 1);
        NSLayoutConstraint *gap = [cs firstObject];
        CHECK([gap firstItem] == b && [gap secondItem] == a && [gap constant] == 8);
        CHECK([gap priority] == 500);

        cs = [NSLayoutConstraint constraintsWithVisualFormat: @"|-gap@250-[a]"
                                                     options: 0 metrics: @{ @"gap": @12, @"low": @250 } views: views];
        CHECK([cs count] == 1 && [[cs firstObject] constant] == 12 && [[cs firstObject] priority] == 250);

        cs = [NSLayoutConstraint constraintsWithVisualFormat: @"[a]-8@low-[b]"
                                                     options: 0 metrics: @{ @"low": @250 } views: views];
        CHECK([cs count] == 1 && [[cs firstObject] priority] == 250);

        BOOL raised = NO;
        @try {
            [NSLayoutConstraint constraintsWithVisualFormat: @"[a]-8@-[b]" options: 0 metrics: nil views: views];
        } @catch (NSException *e) {
            raised = [[e name] isEqualToString: NSInvalidArgumentException];
        }
        CHECK(raised);
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}

// Copyright (C) 2026 Lubos Dolezel
//
// NSLayoutConstraint is an NSAnimatablePropertyContainer
// (https://developer.apple.com/documentation/appkit/nsanimatablepropertycontainer): its animator
// sets properties such as constant on the constraint, inside or outside an NSAnimationContext
// group, and it keeps an animations dictionary.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

int main(void) {
    @autoreleasepool {
        NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        NSLayoutConstraint *constraint = [NSLayoutConstraint constraintWithItem: view
                                                                      attribute: NSLayoutAttributeWidth
                                                                      relatedBy: NSLayoutRelationEqual
                                                                         toItem: nil
                                                                      attribute: NSLayoutAttributeNotAnAttribute
                                                                     multiplier: 1
                                                                       constant: 10];

        CHECK([constraint conformsToProtocol: @protocol(NSAnimatablePropertyContainer)], "conformance");
        CHECK([constraint animator] != nil, "animator is nil");

        [[constraint animator] setConstant: 20];
        CHECK([constraint constant] == 20, "constant %g after animator set", [constraint constant]);

        __block BOOL completed = NO;
        [NSAnimationContext runAnimationGroup: ^(NSAnimationContext *context) {
            context.duration = 0.2;
            [[constraint animator] setConstant: 30];
        } completionHandler: ^{
            completed = YES;
        }];
        for (int i = 0; i < 50 && !completed; i++)
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        CHECK([constraint constant] == 30, "constant %g after group", [constraint constant]);
        CHECK(completed, "completion handler did not run");

        CHECK([constraint animations] == nil || [[constraint animations] count] == 0, "default animations");
        NSAnimation *animation = [[[NSAnimation alloc] init] autorelease];
        [constraint setAnimations: @{ @"constant": animation }];
        CHECK([constraint animationForKey: @"constant"] == animation, "animationForKey");
        CHECK([NSLayoutConstraint defaultAnimationForKey: @"constant"] == nil, "defaultAnimationForKey");
        [view release];
    }
    printf("%s\n", failures ? "FAILED" : "PASS");
    return failures != 0;
}

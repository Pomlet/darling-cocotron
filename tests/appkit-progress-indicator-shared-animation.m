// Copyright (C) 2026 Lubos Dolezel
// Pomlet guest test: animating progress indicators keep advancing each, but those on one run
// loop with the same animation delay share one timer. Stopping or freeing one leaves the others running,
// the timer stops with the last one, even when an indicator stops them all from animate:, without
// over-releasing it, and setting the delay does not start an animation.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    printf("FAIL line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@class CountingIndicator;
static NSMutableSet *senders;
static BOOL stopAllOnTick;
static int indicatorCount;
static CountingIndicator **allIndicators;

@interface CountingIndicator : NSProgressIndicator {
@public
    long ticks;
}
@end
@implementation CountingIndicator
- (void)animate:(id)sender
{
    ticks++;
    [senders addObject:[NSValue valueWithNonretainedObject:sender]];
    [super animate:sender];
    if (stopAllOnTick) {
        stopAllOnTick = NO;
        for (int i = 0; i < indicatorCount; ++i)
            [allIndicators[i] stopAnimation:nil];
    }
}
@end

static void spin(double seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event != nil)
            [NSApp sendEvent:event];
    }
}

static void resetTicks(CountingIndicator **indicators, int count)
{
    for (int i = 0; i < count; ++i)
        if (indicators[i] != nil)
            indicators[i]->ticks = 0;
    [senders removeAllObjects];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        senders = [[NSMutableSet alloc] init];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 100)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered defer:NO];
        [window orderFront:nil];
        enum { count = 20 };
        CountingIndicator *indicators[count];
        for (int i = 0; i < count; ++i) {
            indicators[i] = [[CountingIndicator alloc] initWithFrame:NSMakeRect(i * 18, 10, 16, 16)];
            [indicators[i] setStyle:NSProgressIndicatorStyleSpinning];
            [[window contentView] addSubview:indicators[i]];
        }

        // Setting the delay of a stopped indicator does not start it.
        [indicators[0] setAnimationDelay:5.0 / 60.0];
        spin(0.3);
        CHECK(indicators[0]->ticks == 0);

        indicatorCount = count;
        allIndicators = indicators;
        @autoreleasepool {
            for (int i = 0; i < count; ++i)
                [indicators[i] startAnimation:nil];
        }
        spin(0.5);
        int animated = 0;
        for (int i = 0; i < count; ++i)
            animated += indicators[i]->ticks >= 3;
        printf("indicators animated %d, timers %lu\n", animated, (unsigned long)[senders count]);
        CHECK(animated == count);
        CHECK([senders count] == 1);
        NSTimer *shared = [[[senders anyObject] nonretainedObjectValue] retain];

        // Stopping one, and freeing another, leaves the others running.
        [indicators[1] stopAnimation:nil];
        CountingIndicator *freed = indicators[2];
        indicators[2] = nil;
        @autoreleasepool {
            [freed removeFromSuperview];
        }
        [freed release];
        resetTicks(indicators, 2);
        for (int i = 3; i < count; ++i)
            indicators[i]->ticks = 0;
        spin(0.4);
        CHECK(indicators[1]->ticks == 0);
        CHECK(indicators[0]->ticks >= 2 && indicators[count - 1]->ticks >= 2);

        // An indicator with another delay gets a timer of its own.
        [indicators[3] setAnimationDelay:1.0 / 60.0];
        resetTicks(indicators, 2);
        indicators[3]->ticks = indicators[4]->ticks = 0;
        spin(0.4);
        CHECK([senders count] == 2);
        CHECK(indicators[3]->ticks > indicators[4]->ticks);

        // The shared timer stops with the last indicator.
        @autoreleasepool {
            for (int i = 0; i < count; ++i)
                if (i != 2 && i != 3)
                    [indicators[i] stopAnimation:nil];
        }
        CHECK(![shared isValid]);
        CHECK([shared retainCount] == 1);
        [indicators[3] stopAnimation:nil];
        for (int i = 0; i < count; ++i)
            if (indicators[i] != nil)
                indicators[i]->ticks = 0;
        spin(0.3);
        long after = 0;
        for (int i = 0; i < count; ++i)
            if (indicators[i] != nil)
                after += indicators[i]->ticks;
        CHECK(after == 0);
        [shared release];

        // An indicator that stops them all from animate: ends the shared timer safely.
        @autoreleasepool {
            for (int i = 0; i < 4; ++i)
                [indicators[i] startAnimation:nil];
        }
        stopAllOnTick = YES;
        spin(0.3);
        CHECK(!stopAllOnTick);
        resetTicks(indicators, 4);
        spin(0.3);
        CHECK(indicators[0]->ticks == 0 && indicators[3]->ticks == 0);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}

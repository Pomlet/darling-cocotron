/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Covers a quirk (see -[NSApplication nextEventMatchingMask:untilDate:inMode:dequeue:]): a main-thread perform
// that stops the modal session ends the modal loop right after it; a perform it queues runs after
// -runModalForWindow: returns, not inside the modal loop.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL condition, const char *label)
{
    printf("%s %s\n", condition ? "PASS" : "FAIL", label);
    failures += !condition;
}

static NSArray *modes;
static BOOL modalReturned, laterRanAfterReturn, laterRan, timerStopped;

@interface Stopper : NSObject
@end

@implementation Stopper
- (void)stop:(id)unused
{
    [NSApp stopModal];
    [self performSelectorOnMainThread:@selector(later:) withObject:nil waitUntilDone:NO modes:modes];
}

- (void)later:(id)unused
{
    laterRan = YES;
    laterRanAfterReturn = modalReturned;
}

- (void)timerStop:(NSTimer *)timer
{
    timerStopped = YES;
    [NSApp stopModalWithCode:NSModalResponseOK];
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        modes = @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        Stopper *stopper = [Stopper new];

        [stopper performSelectorOnMainThread:@selector(stop:) withObject:nil waitUntilDone:NO modes:modes];
        NSDate *start = [NSDate date];
        NSModalResponse response = [NSApp runModalForWindow:window];
        modalReturned = YES;
        expect(response == NSModalResponseStop, "the perform's -stopModal ends the session with NSModalResponseStop");
        expect(-[start timeIntervalSinceNow] < 2, "the modal loop ends without an event arriving");
        expect(!laterRan, "a perform queued by the stopping perform does not run inside the modal loop");

        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:1];
        while (!laterRan && [until timeIntervalSinceNow] > 0)
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:until];
        expect(laterRan && laterRanAfterReturn, "it runs after -runModalForWindow: returns");

        NSTimer *timer = [NSTimer timerWithTimeInterval:0.05 target:stopper selector:@selector(timerStop:)
                                               userInfo:nil repeats:NO];
        [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSModalPanelRunLoopMode];
        start = [NSDate date];
        response = [NSApp runModalForWindow:window];
        expect(timerStopped && response == NSModalResponseOK, "a timer's -stopModalWithCode: ends the session with its code");
        expect(-[start timeIntervalSinceNow] < 2, "the timer's stop ends the loop without an event arriving");
        [window orderOut:nil];
    }
    printf(failures ? "FAILED\n" : "ALL PASSED\n");
    return failures != 0;
}

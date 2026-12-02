// SPDX-License-Identifier: MIT
// Pomlet. Needs a window server. No ARC.
// A window delegate that forwards to an inner object, as Microsoft Word's CUIDocumentShellWindowDelegate does,
// is registered for the notifications the inner object handled when it was set. Replacing it unregisters it
// even after the inner object is gone, so the window's later notifications do not reach it; Word quit with
// "-[CUIDocumentShellWindowDelegate windowDidResignKey:]: unrecognized selector" otherwise.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int resigned;

@interface Inner : NSObject
@end

@implementation Inner
- (void) windowDidResignKey: (NSNotification *) note {
    resigned++;
}
@end

@interface Forwarder : NSObject {
@public
    id inner;
}
@end

@implementation Forwarder
- (BOOL) respondsToSelector: (SEL) selector {
    return [super respondsToSelector: selector] || [inner respondsToSelector: selector];
}
- (id) forwardingTargetForSelector: (SEL) selector {
    return inner;
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 150)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: YES];
    Forwarder *forwarder = [[Forwarder alloc] init];
    Inner *inner = [[Inner alloc] init];
    forwarder->inner = inner;
    [window setDelegate: (id) forwarder];
    [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidResignKeyNotification object: window];

    int failures = 0;
    BOOL forwarded = resigned == 1;
    printf("%s: the forwarding delegate gets the notifications its inner object handles\n", forwarded ? "PASS" : "FAIL");
    failures += !forwarded;

    forwarder->inner = nil;
    [window setDelegate: nil];
    BOOL survived = YES;
    @try {
        [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidResignKeyNotification object: window];
    } @catch (NSException *exception) {
        survived = NO;
    }
    printf("%s: a replaced delegate that stopped forwarding gets nothing more\n", survived && resigned == 1 ? "PASS" : "FAIL");
    failures += !(survived && resigned == 1);

    [window release];
    [forwarder release];
    [inner release];
    [pool drain];
    return failures ? 1 : 0;
}

// Copyright (C) 2026 Lubos Dolezel
// NSWindow's delegate is a zeroing weak reference: after the delegate is deallocated the window
// reports no delegate and sends it nothing.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

@interface CloseDelegate : NSObject <NSWindowDelegate>
@end
@implementation CloseDelegate
- (BOOL)windowShouldClose:(NSWindow *)window { return NO; }
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
                                                        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                          backing:NSBackingStoreBuffered defer:YES];
        [window setReleasedWhenClosed:NO];
        CloseDelegate *delegate = [[CloseDelegate alloc] init];
        [window setDelegate:delegate];
        // The getter returns an autoreleased reference, as a weak load does; drain it first.
        @autoreleasepool {
            CHECK([window delegate] == delegate);
        }

        [delegate release];
        CHECK([window delegate] == nil);

        [window orderFront:nil];
        [window performClose:nil];
        CHECK(![window isVisible]);

        [window release];
    }
    puts("PASS");
    return 0;
}

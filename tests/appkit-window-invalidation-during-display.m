// Copyright (C) 2026 Lubos Dolezel
// Pomlet guest test: a view marked for display while the window draws, here by a view
// drawn after it, keeps the window marked too, so the next pass draws it. Before, the window cleared
// its flag after the pass and status bar items invalidated during it were never drawn.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface CountingView : NSView
@property int draws;
@property (assign) NSView *invalidates;
@end

@implementation CountingView
- (void) drawRect: (NSRect) dirtyRect {
    [self setDraws: [self draws] + 1];
    [[self invalidates] setNeedsDisplay: YES];
    [self setInvalidates: nil];
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 100)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: NO] autorelease];
        NSView *content = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
        [window setContentView: content];
        CountingView *first = [[[CountingView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        CountingView *second = [[[CountingView alloc] initWithFrame: NSMakeRect(100, 0, 100, 100)] autorelease];
        [content addSubview: first];
        [content addSubview: second];
        [window orderFront: nil];
        [window displayIfNeeded];
        CHECK([first draws] == 1 && [second draws] == 1);

        [first setNeedsDisplay: YES];
        [second setNeedsDisplay: YES];
        [second setInvalidates: first];
        [window displayIfNeeded];
        CHECK([first draws] == 2 && [second draws] == 2);
        CHECK([first needsDisplay]);
        CHECK([window viewsNeedDisplay]);

        [window displayIfNeeded];
        CHECK([first draws] == 3 && [second draws] == 2);
        CHECK(![first needsDisplay] && ![window viewsNeedDisplay]);
    }
    if (g_failures == 0)
        printf("PASS\n");
    return g_failures != 0;
}

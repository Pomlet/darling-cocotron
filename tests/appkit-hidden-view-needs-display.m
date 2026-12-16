// Copyright (C) 2026 Lubos Dolezel
//
// A hidden view that asks to be redrawn does not make the views behind it redraw, and draws once it is shown
// (itself or its hidden ancestor), layer-backed or not.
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

@interface CountingView : NSView {
@public
    int draws;
    BOOL opaque;
}
@end

@implementation CountingView
- (BOOL)isOpaque { return opaque; }
- (void)drawRect:(NSRect)rect
{
    draws++;
    [[NSColor whiteColor] set];
    NSRectFill(rect);
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 200) styleMask:NSWindowStyleMaskBorderless
                                                         backing:NSBackingStoreBuffered defer:NO];
        CountingView *back = [[[CountingView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)] autorelease];
        CountingView *group = [[[CountingView alloc] initWithFrame:NSMakeRect(10, 10, 100, 100)] autorelease];
        CountingView *spinner = [[[CountingView alloc] initWithFrame:NSMakeRect(10, 10, 20, 20)] autorelease];

        back->opaque = YES;
        [window setContentView:back];
        [back addSubview:group];
        [group addSubview:spinner];
        [window orderFront:nil];
        [window display];

        [spinner setHidden:YES];
        [window display];
        back->draws = group->draws = spinner->draws = 0;
        [spinner setNeedsDisplay:YES];
        [spinner setNeedsDisplayInRect:NSMakeRect(0, 0, 5, 5)];
        CHECK(![back needsDisplay] && ![group needsDisplay], "a hidden view made the views behind it redraw");
        [window displayIfNeeded];
        CHECK(back->draws == 0 && spinner->draws == 0, "drew %d behind and %d hidden", back->draws, spinner->draws);

        [spinner setHidden:NO];
        [window displayIfNeeded];
        CHECK(spinner->draws == 1, "the shown view drew %d times", spinner->draws);

        [group setHidden:YES];
        [window display];
        back->draws = spinner->draws = 0;
        [spinner setNeedsDisplay:YES];
        CHECK(![back needsDisplay], "a view in a hidden group made the views behind it redraw");
        [group setHidden:NO];
        [window displayIfNeeded];
        CHECK(spinner->draws == 1, "the view of the shown group drew %d times", spinner->draws);

        // Layer-backed views keep their drawing in their layers; one that was asked to redraw while hidden must not
        // show its old layer contents once shown.
        [group setWantsLayer:YES];
        [window display];
        [group setHidden:YES];
        [window display];
        spinner->draws = 0;
        [spinner setNeedsDisplay:YES];
        [group setHidden:NO];
        [window displayIfNeeded];
        CHECK(spinner->draws == 1, "the layer-backed view of the shown group drew %d times", spinner->draws);

        [spinner setHidden:YES];
        [window display];
        spinner->draws = 0;
        [spinner setNeedsDisplay:YES];
        [spinner setHidden:NO];
        [window displayIfNeeded];
        CHECK(spinner->draws == 1, "the shown layer-backed view drew %d times", spinner->draws);
        [window close];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}

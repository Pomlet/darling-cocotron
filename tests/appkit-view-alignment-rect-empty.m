// Copyright (C) 2026 Lubos Dolezel
//
// Alignment insets larger than the frame give an empty alignment rect centred where the inset
// rect would be; the frame for an empty alignment rect still adds the insets. Observed on macOS
// (Pomlet tests/appkit/AlignmentGeometryAPIs.m), for an unflipped view in an unflipped superview.
// No ARC, no display server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)

@interface InsetsView : NSView
@end

@implementation InsetsView
- (NSEdgeInsets) alignmentRectInsets {
    return NSEdgeInsetsMake(3, 5, 7, 11);
}
@end

int main(void) {
    @autoreleasepool {
        NSView *parent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
        InsetsView *view = [[[InsetsView alloc] initWithFrame: NSZeroRect] autorelease];
        [parent addSubview: view];

        CHECK(NSEqualRects([view alignmentRectForFrame: NSMakeRect(17, 23, 100, 70)], NSMakeRect(22, 30, 84, 60)));
        CHECK(NSEqualRects([view alignmentRectForFrame: NSMakeRect(17, 23, 0, 0)], NSMakeRect(14, 25, 0, 0)));
        CHECK(NSEqualRects([view alignmentRectForFrame: NSMakeRect(17, 23, 8, 4)], NSMakeRect(18, 27, 0, 0)));
        CHECK(NSEqualRects([view frameForAlignmentRect: NSMakeRect(17, 23, 0, 0)], NSMakeRect(12, 16, 16, 10)));
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

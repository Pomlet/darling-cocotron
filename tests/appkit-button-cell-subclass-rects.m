// SPDX-License-Identifier: MIT
// Pomlet. Needs a window server. No ARC.
// A button cell draws its image and title in the rectangles -imageRectForBounds: and -titleRectForBounds:
// return, as documented. Microsoft's FluentUI buttons (MSFButton) override both to center the image and title
// as a group in the cell's bounds; the cell used to move the title right by the image width once more and
// truncated it ("Com…" for "Comments").
#import <AppKit/AppKit.h>
#include <stdio.h>

static NSRect drawnTitle, drawnImage;

@interface PlacingCell : NSButtonCell
@end

@implementation PlacingCell
- (NSRect) imageRectForBounds: (NSRect) rect {
    return NSMakeRect(10, 4, 16, 16);
}
- (NSRect) titleRectForBounds: (NSRect) rect {
    return NSMakeRect(29, 3, 66, 17);
}
- (void) drawImage: (NSImage *) image withFrame: (NSRect) frame inView: (NSView *) view {
    drawnImage = frame;
}
- (NSRect) drawTitle: (NSAttributedString *) title withFrame: (NSRect) frame inView: (NSView *) view {
    drawnTitle = frame;
    return frame;
}
@end

@interface PlacingButton : NSButton
@end

@implementation PlacingButton
+ (Class) cellClass {
    return [PlacingCell class];
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    PlacingButton *button = [[PlacingButton alloc] initWithFrame: NSMakeRect(20, 20, 120, 24)];
    [button setBordered: NO];
    [button setTitle: @"Comments"];
    [button setImage: [NSImage imageNamed: NSImageNameAddTemplate]];
    [button setImagePosition: NSImageLeft];
    [[window contentView] addSubview: button];
    [window orderFront: nil];
    [button display];

    int failures = 0;
    BOOL image = NSEqualRects(drawnImage, NSMakeRect(10, 4, 16, 16));
    printf("%s: the image is drawn in the subclass's image rectangle (%s)\n", image ? "PASS" : "FAIL",
           [NSStringFromRect(drawnImage) UTF8String]);
    failures += !image;

    BOOL title = drawnTitle.origin.x == 29 && drawnTitle.size.width == 66 && NSMinY(drawnTitle) >= 3 &&
                 NSMaxY(drawnTitle) <= 20;
    printf("%s: the title is drawn in the subclass's title rectangle (%s)\n", title ? "PASS" : "FAIL",
           [NSStringFromRect(drawnTitle) UTF8String]);
    failures += !title;

    [button release];
    [window release];
    [pool drain];
    return failures ? 1 : 0;
}

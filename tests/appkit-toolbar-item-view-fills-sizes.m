// Copyright (C) 2026 Lubos Dolezel
//
// A toolbar item with a minimum and a maximum size gives its view a size within them, whatever frame the
// view came with (the documented meaning of -[NSToolbarItem minSize] and -maxSize: the range the view is
// sized in). A view that starts with an empty frame in an item that may grow to the toolbar's width is as
// wide as the room the toolbar gave the item, and a view larger than its item's maximum shrinks to it.
//
// Build: clang -framework AppKit appkit-toolbar-item-view-fills-sizes.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s: ", __LINE__, #c); fprintf(stderr, __VA_ARGS__); fputc(10, stderr); failures++; } } while (0)

@interface Delegate : NSObject <NSToolbarDelegate>
@end

@implementation Delegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"wide", @"fixed" ];
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarDefaultItemIdentifiers: toolbar];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier willBeInsertedIntoToolbar: (BOOL) flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
    if ([identifier isEqual: @"wide"]) {
        [item setView: [[[NSView alloc] initWithFrame: NSZeroRect] autorelease]];
        [item setMinSize: NSMakeSize(120, 28)];
        [item setMaxSize: NSMakeSize(4000, 28)];
    } else {
        [item setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 50)] autorelease]];
        [item setMinSize: NSMakeSize(60, 20)];
        [item setMaxSize: NSMakeSize(60, 20)];
    }
    return item;
}
@end

static NSToolbarItem *itemNamed(NSToolbar *toolbar, NSString *name) {
    for (NSToolbarItem *item in [toolbar items])
        if ([[item itemIdentifier] isEqual: name])
            return item;
    return nil;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];

        Delegate *delegate = [[Delegate alloc] init];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 900, 200)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"fills"];
        [toolbar setDisplayMode: NSToolbarDisplayModeIconOnly];
        [toolbar setDelegate: delegate];
        [window setToolbar: toolbar];
        [window orderFrontRegardless];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.6]];

        NSView *wide = [itemNamed(toolbar, @"wide") view];
        NSView *fixed = [itemNamed(toolbar, @"fixed") view];
        NSRect wideFrame = [wide convertRect: [wide bounds] toView: nil];
        NSRect fixedFrame = [fixed convertRect: [fixed bounds] toView: nil];

        CHECK(NSWidth(wideFrame) > 600, "wide view %s", [NSStringFromRect(wideFrame) UTF8String]);
        CHECK(fabs(NSHeight(wideFrame) - 28) < 0.5, "wide view %s", [NSStringFromRect(wideFrame) UTF8String]);
        CHECK(fabs(NSWidth(fixedFrame) - 60) < 0.5 && fabs(NSHeight(fixedFrame) - 20) < 0.5, "fixed view %s",
              [NSStringFromRect(fixedFrame) UTF8String]);
        CHECK(NSMaxX(wideFrame) <= NSMinX(fixedFrame) + 0.5, "wide %s overlaps fixed %s",
              [NSStringFromRect(wideFrame) UTF8String], [NSStringFromRect(fixedFrame) UTF8String]);

        // The wide view follows the room its item gets when the window narrows
        [window setContentSize: NSMakeSize(500, 200)];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.4]];
        wideFrame = [wide convertRect: [wide bounds] toView: nil];
        CHECK(NSWidth(wideFrame) > 200 && NSWidth(wideFrame) < 500, "narrowed wide view %s",
              [NSStringFromRect(wideFrame) UTF8String]);

        [window close];
        if (failures) {
            printf("%d FAILED\n", failures);
            return 1;
        }
        printf("ALL PASSED\n");
    }
    return 0;
}

// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// -dragImage:at:offset:event:pasteboard:source:slideBack: drags within one window, for
// appkit-drag-default-source-mask-wayland.sh. The window, titled "legacy-drag", has two rows; in each the
// left half starts a drag and the right half is its target.
// Lower row, "default": the source does not implement -draggingSourceOperationMaskForLocal:, so the
// NSDraggingSource default applies: copy, link, generic and private. The target answers link, which only that
// default allows.
// Upper row, "copy-source": the source allows only copy and the target answers link regardless.
// Prints "READY", then "<row> TARGET mask=<mask>" for each negotiation, "<row> TARGET drop op=<operation>
// data=<data>" at the drop, "<row> TARGET mouse=<1 or 0>", whether +[NSEvent mouseLocation] is where the drop
// is, and "<row> SOURCE ended op=<operation>" when the drag ends. Exits after
// <seconds> (the first argument, default 30).
#import <AppKit/AppKit.h>
#include <stdio.h>

static NSString *const PrivateType = @"org.darlinghq.test.legacy-drag";

@interface Source : NSView
@property (copy) NSString *row;
@end
@implementation Source {
    BOOL _started;
}
- (void) drawRect: (NSRect) rect { [[NSColor blueColor] set]; NSRectFill([self bounds]); }
- (void) mouseDown: (NSEvent *) event { _started = NO; }
- (void) mouseDragged: (NSEvent *) event {
    if (_started) return;
    _started = YES;
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSPasteboardNameDrag];
    [pasteboard declareTypes: @[PrivateType] owner: nil];
    [pasteboard setString: @"item" forType: PrivateType];
    NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(32, 16)];
    [image lockFocus];
    [[NSColor redColor] set];
    NSRectFill(NSMakeRect(0, 0, 32, 16));
    [image unlockFocus];
    [[self window] dragImage: image at: [event locationInWindow] offset: NSZeroSize event: event
                  pasteboard: pasteboard source: self slideBack: NO];
}
- (void) draggedImage: (NSImage *) image endedAt: (NSPoint) point operation: (NSDragOperation) operation {
    printf("%s SOURCE ended op=%lu\n", [_row UTF8String], (unsigned long) operation);
    fflush(stdout);
}
@end

@interface CopySource : Source
@end
@implementation CopySource
- (NSDragOperation) draggingSourceOperationMaskForLocal: (BOOL) local { return NSDragOperationCopy; }
@end

@interface Target : NSView
@property (copy) NSString *row;
@property BOOL alwaysLink;
@end
@implementation Target
- (void) drawRect: (NSRect) rect { [[NSColor greenColor] set]; NSRectFill([self bounds]); }
- (NSDragOperation) answer: (id<NSDraggingInfo>) info {
    printf("%s TARGET mask=%lu\n", [_row UTF8String], (unsigned long) [info draggingSourceOperationMask]);
    fflush(stdout);
    return _alwaysLink ? NSDragOperationLink : [info draggingSourceOperationMask] & NSDragOperationLink;
}
- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>) info { return [self answer: info]; }
- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) info { return [self answer: info]; }
- (BOOL) performDragOperation: (id<NSDraggingInfo>) info {
    printf("%s TARGET drop op=%lu data=%s\n", [_row UTF8String], (unsigned long) [info draggingSourceOperationMask],
           [[[info draggingPasteboard] stringForType: PrivateType] UTF8String]);
    NSPoint mouse = [NSEvent mouseLocation];
    NSPoint drop = [[self window] convertPointToScreen: [info draggingLocation]];
    printf("%s TARGET mouse=%d\n", [_row UTF8String], fabs(mouse.x - drop.x) <= 1 && fabs(mouse.y - drop.y) <= 1);
    fflush(stdout);
    return YES;
}
@end

static void addRow(NSView *content, NSString *row, Class sourceClass, BOOL alwaysLink, CGFloat y) {
    Source *source = [[sourceClass alloc] initWithFrame: NSMakeRect(0, y, 300, 150)];
    source.row = row;
    [content addSubview: source];

    Target *target = [[Target alloc] initWithFrame: NSMakeRect(300, y, 300, 150)];
    target.row = row;
    target.alwaysLink = alwaysLink;
    [target registerForDraggedTypes: @[PrivateType]];
    [content addSubview: target];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"legacy-drag"];
        NSView *content = [window contentView];
        addRow(content, @"default", [Source class], NO, 0);
        addRow(content, @"copy-source", [CopySource class], YES, 150);
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        printf("READY\n");
        fflush(stdout);
        [NSTimer scheduledTimerWithTimeInterval: argc > 1 ? atof(argv[1]) : 30
                                        repeats: NO
                                          block: ^(NSTimer *timer) { exit(0); }];
        [NSApp run];
    }
    return 0;
}

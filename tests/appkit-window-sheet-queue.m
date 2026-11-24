// Copyright (C) 2026 Lubos Dolezel
// A sheet begun while the window already has one waits for it: -sheets lists both, the second is
// attached when the first ends, and each completion handler runs once with its own return code.
// A waiting sheet can be ended before it is shown, and an ended sheet gets back the style mask and
// origin it had before. Closing a sheet, or its window, ends it as cancelled. Needs a display.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSWindow *makeWindow(NSRect rect) {
    return [[NSWindow alloc] initWithContentRect: rect
                                       styleMask: NSWindowStyleMaskTitled
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *parent = makeWindow(NSMakeRect(100, 300, 400, 300));
        [parent makeKeyAndOrderFront: nil];
        spin(0.3);

        NSWindow *first = makeWindow(NSMakeRect(0, 0, 200, 100));
        NSWindow *second = makeWindow(NSMakeRect(0, 0, 200, 100));
        NSWindow *third = makeWindow(NSMakeRect(0, 0, 200, 100));
        __block NSModalResponse firstResponse = -1, secondResponse = -1, thirdResponse = -1;
        __block int calls = 0;
        NSPoint firstOrigin = [first frame].origin;

        [parent beginSheet: first completionHandler: ^(NSModalResponse code) { firstResponse = code; calls++; }];
        [parent beginSheet: second completionHandler: ^(NSModalResponse code) { secondResponse = code; calls++; }];
        [parent beginSheet: third completionHandler: ^(NSModalResponse code) { thirdResponse = code; calls++; }];
        spin(0.5);
        expect([parent attachedSheet] == first, "the first sheet is attached");
        expect([[parent sheets] isEqualToArray: (@[first, second, third])], "all sheets are listed in order");
        expect([second sheetParent] == parent, "a waiting sheet has its parent");

        [parent endSheet: third returnCode: NSModalResponseCancel];
        expect(thirdResponse == NSModalResponseCancel && calls == 1, "a waiting sheet can be ended");
        expect([parent attachedSheet] == first, "ending a waiting sheet keeps the attached one");

        [parent endSheet: first returnCode: NSModalResponseOK];
        spin(0.5);
        expect(firstResponse == NSModalResponseOK && calls == 2, "the first handler runs");
        expect([parent attachedSheet] == second, "the next sheet is attached");

        [parent endSheet: second returnCode: NSModalResponseStop];
        spin(0.5);
        expect(secondResponse == NSModalResponseStop && calls == 3, "the second handler runs");
        expect([[parent sheets] count] == 0 && [second sheetParent] == nil, "no sheet is left");
        expect([first styleMask] == NSWindowStyleMaskTitled && [second styleMask] == NSWindowStyleMaskTitled,
               "an ended sheet gets its own style mask back");
        expect(NSEqualPoints([first frame].origin, firstOrigin), "an ended sheet gets its own origin back");

        // Closing a window ends its sheets as cancelled; closing a sheet ends it.
        __block NSModalResponse closedResponse = -1;
        [parent beginSheet: first completionHandler: ^(NSModalResponse code) { closedResponse = code; }];
        spin(0.5);
        [first close];
        expect(closedResponse == NSModalResponseCancel && [parent attachedSheet] == nil, "a closed sheet ends");

        __block int cancelled = 0;
        [parent beginSheet: second completionHandler: ^(NSModalResponse code) { cancelled += code == NSModalResponseCancel; }];
        [parent beginSheet: third completionHandler: ^(NSModalResponse code) { cancelled += code == NSModalResponseCancel; }];
        spin(0.5);
        [parent close];
        expect(cancelled == 2 && [[parent sheets] count] == 0, "a closed window ends its sheets");

        [second close];
        [third close];
    }

    if (failures == 0)
        printf("PASS appkit-window-sheet-queue\n");
    return failures != 0;
}

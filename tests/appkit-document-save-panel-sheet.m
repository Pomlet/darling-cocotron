/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A document with a window runs its save panel as a sheet on that window:
// -runModalSavePanelForSaveOperation:delegate:didSaveSelector:contextInfo: returns while the panel is still up, and
// the delegate hears the outcome when the sheet ends, here cancelled, once, with didSave NO and its context.
// Evidence: the call completes asynchronously on macOS (cocoa-dev, April 2016,
// https://lists.apple.com/archives/cocoa-dev/2016/Apr/msg00099.html). Needs a display. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

@interface Recorder : NSObject {
@public
    int _calls;
    BOOL _didSave;
    void *_context;
}
@end

@implementation Recorder
- (void) document: (NSDocument *) document didSave: (BOOL) didSave contextInfo: (void *) context {
    _calls++;
    _didSave = didSave;
    _context = context;
}
@end

static void spin(void) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 0.5];
    while ([limit timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSDocument *document = [[NSDocument alloc] initWithType: @"public.plain-text" error: NULL];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        NSWindowController *controller = [[NSWindowController alloc] initWithWindow: window];
        [document addWindowController: controller];
        [window makeKeyAndOrderFront: nil];
        spin();

        Recorder *recorder = [Recorder new];
        static int context;
        [document runModalSavePanelForSaveOperation: NSSaveAsOperation delegate: recorder
                                    didSaveSelector: @selector(document:didSave:contextInfo:) contextInfo: &context];
        expect(recorder->_calls == 0, "the call returns before the delegate hears of the outcome");
        NSWindow *sheet = [window attachedSheet];
        expect([sheet isKindOfClass: [NSSavePanel class]], "the save panel is the window's sheet");
        spin();

        [(NSSavePanel *) sheet cancel: nil];
        spin();
        expect(recorder->_calls == 1, "the delegate hears of the cancelled save once");
        expect(!recorder->_didSave && recorder->_context == &context, "with didSave NO and its context");
        expect([window attachedSheet] == nil, "the sheet is gone");

        [recorder release];
        [document removeWindowController: controller];
        [controller release];
        [window release];
        [document release];
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}

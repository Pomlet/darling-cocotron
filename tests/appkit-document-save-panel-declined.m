/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// When -prepareSavePanel: returns NO, -runModalSavePanelForSaveOperation:delegate:didSaveSelector:contextInfo:
// cancels the save without running the panel, and still sends the didSaveSelector to the delegate, once, with
// didSave NO and the caller's context. Needs a display for the save panel. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

@interface DecliningDocument : NSDocument {
@public
    int _prepared;
}
@end

@implementation DecliningDocument
- (BOOL) prepareSavePanel: (NSSavePanel *) panel {
    _prepared++;
    return NO;
}
@end

@interface Recorder : NSObject {
@public
    int _calls;
    BOOL _didSave;
    NSDocument *_document;
    void *_context;
}
@end

@implementation Recorder
- (void) document: (NSDocument *) document didSave: (BOOL) didSave contextInfo: (void *) context {
    _calls++;
    _didSave = didSave;
    _document = document;
    _context = context;
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        DecliningDocument *document = [[DecliningDocument alloc] initWithType: @"public.plain-text" error: NULL];
        Recorder *recorder = [Recorder new];
        recorder->_didSave = YES;
        static int context;

        [document runModalSavePanelForSaveOperation: NSSaveAsOperation delegate: recorder
                                    didSaveSelector: @selector(document:didSave:contextInfo:) contextInfo: &context];
        expect(document->_prepared == 1, "the panel is offered to -prepareSavePanel:");
        expect(recorder->_calls == 1, "the delegate hears of the declined save once");
        expect(!recorder->_didSave, "the declined save did not save");
        expect(recorder->_document == document && recorder->_context == &context,
               "the callback names the document and passes the context through");
        expect([document fileURL] == nil, "the document keeps having no file");

        [recorder release];
        [document release];
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}

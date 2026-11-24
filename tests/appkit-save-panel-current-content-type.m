// Copyright (C) 2026 Lubos Dolezel
//
// NSSavePanel's currentContentType is the first allowed content type until one is chosen, and nil
// without allowed types. Choosing a type swaps a name's extension of the previous type for its own,
// a name without an allowed extension is saved with the chosen type's, a type that is no longer
// allowed falls back to the first allowed one, and a type that is not data raises.
// The panel is run modally and confirmed with -ok:. Needs a display. No ARC.
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UTType.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        char temp[] = "/tmp/darling-save-panel-type-XXXXXX";
        if (!mkdtemp(temp))
            return 2;
        NSString *directory = [NSString stringWithUTF8String: temp];
        UTType *text = [UTType typeWithIdentifier: @"public.plain-text"];
        UTType *html = [UTType typeWithIdentifier: @"public.html"];

        NSSavePanel *panel = [NSSavePanel savePanel];
        CHECK([panel currentContentType] == nil);
        [panel setAllowedContentTypes: @[text, html]];
        CHECK([[[panel currentContentType] identifier] isEqualToString: @"public.plain-text"]);

        [panel setNameFieldStringValue: @"notes.txt"];
        [panel setCurrentContentType: html];
        CHECK([[[panel currentContentType] identifier] isEqualToString: @"public.html"]);
        CHECK([[panel nameFieldStringValue] isEqualToString: @"notes.html"]);

        [panel setNameFieldStringValue: @"notes.md"];
        [panel setCurrentContentType: text];
        CHECK([[panel nameFieldStringValue] isEqualToString: @"notes.md"]);
        [panel setCurrentContentType: nil];
        CHECK([[[panel currentContentType] identifier] isEqualToString: @"public.plain-text"]);

        BOOL raised = NO;
        @try {
            [panel setCurrentContentType: [UTType typeWithIdentifier: @"public.item"]];
        } @catch (NSException *exception) {
            raised = [[exception name] isEqualToString: NSInvalidArgumentException];
        }
        CHECK(raised);

        [panel setCurrentContentType: html];
        [panel setAllowedContentTypes: @[text]];
        CHECK([[[panel currentContentType] identifier] isEqualToString: @"public.plain-text"]);

        [panel setAllowedContentTypes: @[text, html]];
        [panel setCurrentContentType: html];
        [panel setDirectoryURL: [NSURL fileURLWithPath: directory]];
        [panel setNameFieldStringValue: @"draft"];
        [panel performSelector: @selector(ok:) withObject: nil afterDelay: 0.5
                       inModes: @[NSModalPanelRunLoopMode, NSDefaultRunLoopMode]];
        CHECK([panel runModal] == NSModalResponseOK);
        CHECK([[[panel URL] lastPathComponent] isEqualToString: @"draft.html"]);

        [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
    }
    puts("PASS");
    return 0;
}

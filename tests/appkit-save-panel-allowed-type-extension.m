// Copyright (C) 2026 Lubos Dolezel
//
// NSSavePanel's allowedFileTypes may name filename extensions or uniform type
// identifiers. A name typed without an allowed extension gets the extension of
// the first allowed type, which for a type identifier is its preferred filename
// extension ("public.plain-text" gives "txt"), not the identifier itself. An
// extension whose type conforms to an allowed type identifier is kept. A recognized
// extension that is not allowed makes the panel ask; its answer here is the button
// given, and it offers the typed extension only when other types are allowed
// (https://developer.apple.com/documentation/appkit/nssavepanel/allowsotherfiletypes).
// Using the allowed extension swaps it for the typed one (inference, see NSSavePanel.m).
// The panel is run modally and confirmed with -ok:. Needs a display. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

static void expectSaved(NSString *directory, NSArray *types, BOOL allowsOther, NSString *typed, NSString *expected,
                        NSModalResponse answer) {
    NSSavePanel *panel = [NSSavePanel savePanel];
    [panel setDirectoryURL: [NSURL fileURLWithPath: directory]];
    [panel setAllowedFileTypes: types];
    [panel setAllowsOtherFileTypes: allowsOther];
    [panel setNameFieldStringValue: typed];
    [panel performSelector: @selector(ok:) withObject: nil afterDelay: 0.5
                   inModes: @[NSModalPanelRunLoopMode, NSDefaultRunLoopMode]];
    __block NSInteger buttons = 0;
    NSTimer *answering = [NSTimer timerWithTimeInterval: 0.05 repeats: YES block: ^(NSTimer *timer) {
        NSWindow *modal = [NSApp modalWindow];
        if (modal != nil && modal != panel && buttons == 0) {
            buttons = 1;
            for (NSView *view in [[modal contentView] subviews])
                if ([view isKindOfClass: [NSButton class]] && [[(NSButton *) view title] hasPrefix: @"Use "])
                    buttons++;
            [NSApp stopModalWithCode: answer];
        }
    }];
    [[NSRunLoop currentRunLoop] addTimer: answering forMode: NSModalPanelRunLoopMode];
    NSInteger result = [panel runModal];
    [answering invalidate];
    NSString *name = [[panel URL] lastPathComponent];
    NSInteger expectedButtons = answer == 0 ? 0 : 1 + (allowsOther ? 2 : 1);
    BOOL ok = result == NSModalResponseOK && [name isEqualToString: expected] && buttons == expectedButtons &&
              [panel allowsOtherFileTypes] == allowsOther;
    printf("%s \"%s\" with %s%s: saved as \"%s\", expected \"%s\"\n", ok ? "PASS" : "FAIL", [typed UTF8String],
           [[types componentsJoinedByString: @", "] UTF8String], allowsOther ? " (other types allowed)" : "",
           name ? [name UTF8String] : "(none)", [expected UTF8String]);
    failures += !ok;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        char temp[] = "/tmp/darling-save-panel-XXXXXX";
        if (!mkdtemp(temp))
            return 2;
        NSString *directory = [NSString stringWithUTF8String: temp];

        expectSaved(directory, @[@"public.plain-text"], NO, @"name", @"name.txt", 0);
        expectSaved(directory, @[@"public.plain-text", @"md"], YES, @"notes", @"notes.txt", 0);
        expectSaved(directory, @[@"public.html"], NO, @"page", @"page.html", 0);
        expectSaved(directory, @[@"public.plain-text"], NO, @"readme.txt", @"readme.txt", 0);
        expectSaved(directory, @[@"public.plain-text"], NO, @"readme.text", @"readme.text", 0);
        expectSaved(directory, @[@"public.plain-text", @"md"], NO, @"doc.md", @"doc.md", 0);
        expectSaved(directory, @[@"public.plain-text"], NO, @"image.png", @"image.txt", NSAlertFirstButtonReturn);
        expectSaved(directory, @[@"public.plain-text"], YES, @"image.png", @"image.png", NSAlertThirdButtonReturn);
        expectSaved(directory, @[@"public.plain-text"], YES, @"image.png", @"image.txt", NSAlertFirstButtonReturn);
        expectSaved(directory, @[@"tar.gz"], NO, @"archive", @"archive.tar.gz", 0);
        expectSaved(directory, @[@"tar.gz"], NO, @"archive.TAR.GZ", @"archive.TAR.GZ", 0);
        expectSaved(directory, @[@"rtf"], NO, @"letter", @"letter.rtf", 0);

        [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}

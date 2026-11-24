// Copyright (C) 2026 Lubos Dolezel
//
// A save panel with showsContentTypes shows a menu of its allowed content types, named by the
// delegate's -panel:displayNameForType: or else by the type itself. Equal names stay separate items,
// the current type is selected, and choosing an item sets currentContentType and the name's
// extension. Hiding it or allowing no types removes the menu; an open panel never shows it.
// Needs a display. No ARC.
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UTType.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

@interface Namer : NSObject <NSOpenSavePanelDelegate>
@end

@implementation Namer
- (NSString *) panel: (id) sender displayNameForType: (UTType *) type {
    return @"Document";
}
@end

static NSPopUpButton *formatMenu(NSSavePanel *panel) {
    for (NSView *view in [[panel contentView] subviews]) {
        if (![view isKindOfClass: [NSPopUpButton class]] || [view isHidden])
            continue;
        id first = [[(NSPopUpButton *) view itemAtIndex: 0] representedObject];
        if ([first isKindOfClass: [UTType class]])
            return (NSPopUpButton *) view;
    }
    return nil;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        UTType *text = [UTType typeWithIdentifier: @"public.plain-text"];
        UTType *html = [UTType typeWithIdentifier: @"public.html"];

        NSSavePanel *panel = [NSSavePanel savePanel];
        CHECK(![panel showsContentTypes]);
        [panel setAllowedContentTypes: @[text, html]];
        CHECK(formatMenu(panel) == nil);

        [panel setShowsContentTypes: YES];
        NSPopUpButton *menu = formatMenu(panel);
        CHECK(menu != nil && [menu numberOfItems] == 2);
        CHECK([[[menu itemAtIndex: 0] title] length] > 0);
        CHECK([[menu selectedItem] representedObject] == [[menu itemAtIndex: 0] representedObject]);

        Namer *namer = [[[Namer alloc] init] autorelease];
        [panel setDelegate: namer];
        menu = formatMenu(panel);
        CHECK([menu numberOfItems] == 2);
        CHECK([[[menu itemAtIndex: 1] title] isEqualToString: @"Document"]);

        [panel setNameFieldStringValue: @"notes.txt"];
        [menu selectItemAtIndex: 1];
        [NSApp sendAction: [menu action] to: [menu target] from: menu];
        CHECK([[[panel currentContentType] identifier] isEqualToString: @"public.html"]);
        CHECK([[panel nameFieldStringValue] isEqualToString: @"notes.html"]);

        [panel setCurrentContentType: text];
        CHECK([[[[menu selectedItem] representedObject] identifier] isEqualToString: @"public.plain-text"]);

        [panel setShowsContentTypes: NO];
        CHECK(formatMenu(panel) == nil);
        [panel setShowsContentTypes: YES];
        [panel setAllowedContentTypes: @[]];
        CHECK(formatMenu(panel) == nil);
        [panel setDelegate: nil];

        NSOpenPanel *open = [NSOpenPanel openPanel];
        [open setAllowedContentTypes: @[text]];
        [open setShowsContentTypes: YES];
        CHECK(formatMenu(open) == nil);
    }
    puts("PASS");
    return 0;
}

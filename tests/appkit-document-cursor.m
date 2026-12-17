// CFLAGS: -framework Foundation -framework AppKit
//
// A scroll view's document cursor is its clip view's
// (https://developer.apple.com/documentation/appkit/nsscrollview/documentcursor), and a cursor told to set itself on
// mouse entered or exited becomes the current cursor on that event
// (https://developer.apple.com/documentation/appkit/nscursor/mouseentered(_:)).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 150)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)] autorelease];
        [scrollView setDocumentView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)] autorelease]];
        [[window contentView] addSubview: scrollView];

        [scrollView setDocumentCursor: [NSCursor IBeamCursor]];
        CHECK([[scrollView contentView] documentCursor] == [NSCursor IBeamCursor], "the clip view has %p",
              [[scrollView contentView] documentCursor]);

        [[scrollView contentView] setDocumentCursor: [NSCursor crosshairCursor]];
        CHECK([scrollView documentCursor] == [NSCursor crosshairCursor], "the scroll view reports %p",
              [scrollView documentCursor]);

        [window setFrame: NSMakeRect(100, 100, 260, 200) display: NO];
        [scrollView setDocumentCursor: nil];
        CHECK([[scrollView contentView] documentCursor] == nil, "clearing kept %p",
              [[scrollView contentView] documentCursor]);

        [[NSCursor arrowCursor] set];
        NSCursor *hand = [NSCursor pointingHandCursor];
        [hand mouseEntered: nil];
        CHECK([NSCursor currentCursor] == [NSCursor arrowCursor], "mouseEntered: set a cursor not asked to");
        [hand setOnMouseEntered: YES];
        [hand mouseEntered: nil];
        CHECK([NSCursor currentCursor] == hand, "mouseEntered: left %p", [NSCursor currentCursor]);

        [[NSCursor arrowCursor] set];
        NSCursor *beam = [NSCursor IBeamCursor];
        [beam setOnMouseExited: YES];
        [beam mouseExited: nil];
        CHECK([NSCursor currentCursor] == beam, "mouseExited: left %p", [NSCursor currentCursor]);
        [window close];
    }
    printf(failures ? "FAIL (%d)\n" : "DOCUMENT CURSOR PASS\n", failures);
    return failures != 0;
}

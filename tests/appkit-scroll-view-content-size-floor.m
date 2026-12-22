// A scroll view whose frame is smaller than its legacy scrollers and border
// tiles a clip view of zero size, never a negative one: -contentSize and the
// clip view frame stay non-negative (a negative NSSize is invalid per the
// NSSize documentation).
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSZeroRect];
        [scroll setScrollerStyle: NSScrollerStyleLegacy];
        [scroll setBorderType: NSBezelBorder];
        [scroll setHasVerticalScroller: YES];
        [scroll setHasHorizontalScroller: YES];
        [scroll setDocumentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)]];
        [scroll tile];

        NSSize content = [scroll contentSize];
        NSSize clip = [[scroll contentView] frame].size;
        if (content.width != 0 || content.height != 0 || clip.width != 0 || clip.height != 0) {
            fprintf(stderr, "FAIL contentSize {%g,%g}, clip view {%g,%g}, expected {0,0}\n", content.width,
                    content.height, clip.width, clip.height);
            return 1;
        }

        [scroll setFrame: NSMakeRect(0, 0, 200, 100)];
        content = [scroll contentSize];
        if (content.width <= 0 || content.width >= 200 || content.height <= 0 || content.height >= 100) {
            fprintf(stderr, "FAIL contentSize after growing {%g,%g}\n", content.width, content.height);
            return 1;
        }
    }
    printf("PASS\n");
    return 0;
}

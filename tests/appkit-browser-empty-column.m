// Copyright (C) 2026 Lubos Dolezel
//
// An NSBrowser is loaded once column zero has been, even when the column is empty, and redrawing an
// empty browser does not ask its delegate for the column again. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

@interface EmptyColumns : NSObject {
@public
    int loads;
}
@end

@implementation EmptyColumns
- (NSInteger) browser: (NSBrowser *) browser numberOfRowsInColumn: (NSInteger) column {
    loads++;
    return 0;
}

- (void) browser: (NSBrowser *) browser willDisplayCell: (id) cell atRow: (NSInteger) row column: (NSInteger) column {
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        EmptyColumns *delegate = [[[EmptyColumns alloc] init] autorelease];
        NSBrowser *browser = [[[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)] autorelease];
        [browser setDelegate: delegate];
        [browser tile];
        CHECK(![browser isLoaded]);

        [browser viewWillDraw];
        CHECK([browser isLoaded] && delegate->loads == 1);
        [browser viewWillDraw];
        [browser viewWillDraw];
        CHECK(delegate->loads == 1);
    }
    puts("PASS");
    return 0;
}

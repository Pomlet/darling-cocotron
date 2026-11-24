// Copyright (C) 2026 Lubos Dolezel
// NSImageView keeps its animates setting, YES for a new view as Apple's NSImageView reference
// states ("The default value of this property is true"), and an archive keeps it.
#import <AppKit/AppKit.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSImageView *view = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
        CHECK([view animates]);
        CHECK([[NSImageView imageViewWithImage: [[[NSImage alloc] initWithSize: NSMakeSize(1, 1)] autorelease]] animates]);

        [view setAnimates: NO];
        CHECK(![view animates]);

        NSImageView *copy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: view]];
        CHECK(copy != nil && ![copy animates]);
    }
    puts("PASS");
    return 0;
}

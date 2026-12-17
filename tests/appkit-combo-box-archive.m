// CFLAGS: -framework Foundation -framework AppKit
//
// NSComboBoxCell conforms to NSCoding: a keyed archive of a combo box keeps its items, visible item count,
// completion and scroller settings.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSComboBox *box = [[[NSComboBox alloc] initWithFrame: NSMakeRect(0, 0, 150, 26)] autorelease];
        [box addItemsWithObjectValues: @[ @"Alpha", @"Beta" ]];
        [box setNumberOfVisibleItems: 9];
        [box setCompletes: YES];
        [box setHasVerticalScroller: NO];
        [box setStringValue: @"Beta"];

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject: box];
        NSComboBox *copy = [NSKeyedUnarchiver unarchiveObjectWithData: data];

        CHECK([copy isKindOfClass: [NSComboBox class]], "unarchived %s", [[[copy class] description] UTF8String]);
        NSArray *items = @[ @"Alpha", @"Beta" ];
        CHECK([[copy objectValues] isEqual: items], "items %s",
              [[[copy objectValues] description] UTF8String]);
        CHECK([copy numberOfVisibleItems] == 9, "%ld visible items", (long) [copy numberOfVisibleItems]);
        CHECK([copy completes], "completion was lost");
        CHECK(![copy hasVerticalScroller], "the vertical scroller came back");
        CHECK([[copy stringValue] isEqualToString: @"Beta"] && [copy indexOfSelectedItem] == 1,
              "text %s, selected %ld", [[copy stringValue] UTF8String], (long) [copy indexOfSelectedItem]);
    }
    printf(failures ? "FAIL (%d)\n" : "COMBO BOX ARCHIVE PASS\n", failures);
    return failures != 0;
}

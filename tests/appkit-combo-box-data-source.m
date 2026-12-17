// CFLAGS: -framework Foundation -framework AppKit
//
// A combo box with usesDataSource takes its pop-up items from its data source (NSComboBoxDataSource set on the
// NSComboBox, or NSComboBoxCellDataSource set on the cell): numberOfItems, selectItemAtIndex:, indexOfSelectedItem
// and completion all see the data source's items, and reloadData picks up a changed list.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface BoxSource : NSObject <NSComboBoxDataSource> {
@public
    NSArray *items;
    NSComboBox *asked;
}
@end

@implementation BoxSource
- (NSInteger) numberOfItemsInComboBox: (NSComboBox *) comboBox {
    asked = comboBox;
    return [items count];
}

- (id) comboBox: (NSComboBox *) comboBox objectValueForItemAtIndex: (NSInteger) index {
    return [items objectAtIndex: index];
}
@end

@interface CellSource : NSObject <NSComboBoxCellDataSource>
@end

@implementation CellSource
- (NSInteger) numberOfItemsInComboBoxCell: (NSComboBoxCell *) cell {
    return 2;
}

- (id) comboBoxCell: (NSComboBoxCell *) cell objectValueForItemAtIndex: (NSInteger) index {
    return index == 0 ? @"Left" : @"Right";
}
@end

@interface NSComboBoxCell (Completion)
- (NSString *) completedString: (NSString *) string;
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSComboBox *box = [[[NSComboBox alloc] initWithFrame: NSMakeRect(0, 0, 150, 26)] autorelease];
        BoxSource *source = [[[BoxSource alloc] init] autorelease];
        source->items = @[ @"Alpha", @"Beta", @"Gamma" ];
        [box setUsesDataSource: YES];
        [box setDataSource: source];

        CHECK([box numberOfItems] == 3, "%ld items, expected 3", (long) [box numberOfItems]);
        CHECK(source->asked == box, "the data source was not asked with the combo box");
        [box selectItemAtIndex: 1];
        CHECK([[box stringValue] isEqualToString: @"Beta"], "selecting item 1 shows %s", [[box stringValue] UTF8String]);
        CHECK([box indexOfSelectedItem] == 1, "selected index %ld, expected 1", (long) [box indexOfSelectedItem]);
        CHECK([[[box cell] completedString: @"Ga"] isEqualToString: @"Gamma"], "\"Ga\" completes to %s",
              [[[box cell] completedString: @"Ga"] UTF8String]);

        source->items = @[ @"Delta" ];
        [box reloadData];
        CHECK([box numberOfItems] == 1, "%ld items after reloadData, expected 1", (long) [box numberOfItems]);
        [box selectItemAtIndex: 2];
        CHECK([[box stringValue] isEqualToString: @"Beta"], "selecting past the end changed the text to %s",
              [[box stringValue] UTF8String]);

        NSComboBoxCell *cell = [[[NSComboBoxCell alloc] initTextCell: @""] autorelease];
        CellSource *cellSource = [[[CellSource alloc] init] autorelease];
        [cell setUsesDataSource: YES];
        [cell setDataSource: cellSource];
        CHECK([cell numberOfItems] == 2, "the cell has %ld items, expected 2", (long) [cell numberOfItems]);
        [cell selectItemAtIndex: 1];
        CHECK([[cell stringValue] isEqualToString: @"Right"], "the cell shows %s", [[cell stringValue] UTF8String]);
    }
    printf(failures ? "FAIL (%d)\n" : "COMBO BOX DATA SOURCE PASS\n", failures);
    return failures != 0;
}

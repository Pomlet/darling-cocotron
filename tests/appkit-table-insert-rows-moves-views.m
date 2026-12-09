// https://developer.apple.com/documentation/appkit/nstableview/insertrows(at:withanimation:)
// After rows of a view-based table are inserted, removed or moved, every other row keeps the view it showed, now
// at its new row; only an inserted row asks the delegate for a view, and a removed row's view leaves the table.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface Rows : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@property (retain) NSMutableArray *items;
@property NSInteger asked;
@end

@implementation Rows
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return [self.items count];
}

- (NSView *) tableView: (NSTableView *) table viewForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    self.asked++;
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 17)] autorelease];
    [field setStringValue: [self.items objectAtIndex: row]];
    return field;
}
@end

static NSString *shown(NSTableView *table, NSInteger row) {
    return [(NSTextField *) [table viewAtColumn: 0 row: row makeIfNecessary: YES] stringValue];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        Rows *rows = [[Rows new] autorelease];
        rows.items = [NSMutableArray arrayWithObjects: @"A", @"B", @"C", nil];
        NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 300)] autorelease];
        [table addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease]];
        [table setDelegate: rows];
        [table setDataSource: rows];
        for (NSInteger row = 0; row < 3; row++)
            shown(table, row);
        NSView *viewOfB = [table viewAtColumn: 0 row: 1 makeIfNecessary: NO];

        [rows.items insertObject: @"X" atIndex: 1];
        rows.asked = 0;
        [table insertRowsAtIndexes: [NSIndexSet indexSetWithIndex: 1] withAnimation: NSTableViewAnimationEffectNone];
        CHECK([table numberOfRows] == 4);
        CHECK([table viewAtColumn: 0 row: 2 makeIfNecessary: NO] == viewOfB);
        CHECK([shown(table, 0) isEqual: @"A"]);
        CHECK([shown(table, 1) isEqual: @"X"]);
        CHECK([shown(table, 2) isEqual: @"B"]);
        CHECK([shown(table, 3) isEqual: @"C"]);
        CHECK(rows.asked == 1);

        [rows.items removeObjectAtIndex: 0];
        [table removeRowsAtIndexes: [NSIndexSet indexSetWithIndex: 0] withAnimation: NSTableViewAnimationEffectNone];
        CHECK([table numberOfRows] == 3);
        CHECK([table viewAtColumn: 0 row: 1 makeIfNecessary: NO] == viewOfB);
        CHECK([shown(table, 0) isEqual: @"X"]);
        CHECK([shown(table, 2) isEqual: @"C"]);

        [rows.items removeObjectAtIndex: 0];
        [rows.items insertObject: @"X" atIndex: 2];
        [table moveRowAtIndex: 0 toIndex: 2];
        CHECK([table viewAtColumn: 0 row: 0 makeIfNecessary: NO] == viewOfB);
        CHECK([shown(table, 0) isEqual: @"B"]);
        CHECK([shown(table, 1) isEqual: @"C"]);
        CHECK([shown(table, 2) isEqual: @"X"]);
        CHECK(rows.asked == 1);
    }
    if (g_failures) { printf("%d failure(s)\n", g_failures); return 1; }
    printf("ok\n");
    return 0;
}

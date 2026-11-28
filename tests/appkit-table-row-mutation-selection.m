// NSTableView row insertion, removal and moves keep the
// selection on the same rows, a removed selected row leaves the selection, a batch
// posts one selection notification at its outermost endUpdates, rows out of range
// raise, an empty table has no forced selection, and the registered nibs read back.
// No window is shown.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static BOOL raises(void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *exception) {
        return YES;
    }
    return NO;
}

@interface Rows : NSObject <NSTableViewDataSource> {
@public
    NSInteger count;
}
@end

@implementation Rows
- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView {
    return count;
}
- (id) tableView: (NSTableView *) tableView objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return @"";
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Rows *rows = [[[Rows alloc] init] autorelease];
        NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
        [table addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"a"] autorelease]];
        [table setAllowsEmptySelection: NO];
        [table setAllowsMultipleSelection: YES];
        [table setDataSource: rows];
        [table reloadData];
        expect([table selectedRow] == -1, "an empty table selects no row");

        rows->count = 5;
        [table reloadData];
        [table selectRowIndexes: [NSIndexSet indexSetWithIndex: 2] byExtendingSelection: NO];

        rows->count = 6;
        [table insertRowsAtIndexes: [NSIndexSet indexSetWithIndex: 0] withAnimation: NSTableViewAnimationEffectNone];
        expect([table selectedRow] == 3, "inserting above the selection moves it down");

        [table moveRowAtIndex: 3 toIndex: 5];
        expect([table selectedRow] == 5, "moving the selected row moves the selection");

        [table selectRowIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(4, 2)] byExtendingSelection: NO];
        rows->count = 5;
        [table removeRowsAtIndexes: [NSIndexSet indexSetWithIndex: 4] withAnimation: NSTableViewAnimationEffectNone];
        expect([[table selectedRowIndexes] isEqualToIndexSet: [NSIndexSet indexSetWithIndex: 4]],
               "removing a selected row drops it and moves the rows below up");
        expect([table numberOfRows] == 5, "the row count follows the removal");

        __block int notifications = 0;
        id observer = [[NSNotificationCenter defaultCenter]
            addObserverForName: NSTableViewSelectionDidChangeNotification object: table queue: nil
                    usingBlock: ^(NSNotification *note) { notifications++; }];

        [table beginUpdates];
        rows->count = 7;
        [table insertRowsAtIndexes: [NSIndexSet indexSetWithIndex: 0] withAnimation: NSTableViewAnimationEffectNone];
        [table beginUpdates];
        [table insertRowsAtIndexes: [NSIndexSet indexSetWithIndex: 0] withAnimation: NSTableViewAnimationEffectNone];
        [table endUpdates];
        expect(notifications == 0, "a batch defers the selection notification");
        [table endUpdates];
        expect([table numberOfRows] == 7, "inserts in one batch are checked against the batch's count");
        expect(notifications == 1, "the outermost endUpdates posts the selection change once");
        expect([table selectedRow] == 6, "both inserts above the selection move it down");

        [[NSNotificationCenter defaultCenter] removeObserver: observer];

        expect(raises(^{ [table removeRowsAtIndexes: [NSIndexSet indexSetWithIndex: 9]
                                       withAnimation: NSTableViewAnimationEffectNone]; }),
               "removing a row beyond the table raises");
        expect(raises(^{ [table moveRowAtIndex: 0 toIndex: 9]; }), "moving a row beyond the table raises");

        NSNib *nib = [[[NSNib alloc] initWithNibData: [NSData data] bundle: nil] autorelease];
        [table registerNib: nib forIdentifier: @"cell"];
        expect([[table registeredNibsByIdentifier] objectForKey: @"cell"] == nib, "a registered nib reads back");
    }
    printf("table row mutation selection: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}

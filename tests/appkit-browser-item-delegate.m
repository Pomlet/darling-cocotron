// Copyright (C) 2026 Lubos Dolezel
//
// An NSBrowser whose delegate implements the item delegate methods fills its columns from model
// items: column zero holds the children of the root item, and selecting a branch loads its children.
// rowHeight defaults to 17, raises for a matrix delegate, keeps a fractional value while laying rows
// out at whole points, and rejects heights that are not positive. No ARC.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

@interface ItemTree : NSObject
@end

@implementation ItemTree
- (id) rootItemForBrowser: (NSBrowser *) browser {
    return @"Root";
}

- (NSInteger) browser: (NSBrowser *) browser numberOfChildrenOfItem: (id) item {
    return [item isEqual: @"Root"] ? 2 : [item isEqual: @"Folder"] ? 1 : 0;
}

- (id) browser: (NSBrowser *) browser child: (NSInteger) index ofItem: (id) item {
    return [item isEqual: @"Root"] ? [@[@"Folder", @"File"] objectAtIndex: index] : @"Child";
}

- (BOOL) browser: (NSBrowser *) browser isLeafItem: (id) item {
    return ![item isEqual: @"Folder"];
}

- (id) browser: (NSBrowser *) browser objectValueForItem: (id) item {
    return [@"Label: " stringByAppendingString: item];
}
@end

@interface MatrixRows : NSObject
@end

@implementation MatrixRows
- (NSInteger) browser: (NSBrowser *) browser numberOfRowsInColumn: (NSInteger) column {
    return 1;
}

- (void) browser: (NSBrowser *) browser willDisplayCell: (id) cell atRow: (NSInteger) row column: (NSInteger) column {
}
@end

static BOOL raises(void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *exception) {
        return YES;
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        MatrixRows *matrixRows = [[[MatrixRows alloc] init] autorelease];
        ItemTree *tree = [[[ItemTree alloc] init] autorelease];
        NSBrowser *browser = [[[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];

        [browser setDelegate: matrixRows];
        CHECK(raises(^{ [browser rowHeight]; }));
        CHECK(raises(^{ [browser setRowHeight: 20]; }));

        [browser setDelegate: tree];
        [browser setMaxVisibleColumns: 2];
        [browser setAllowsEmptySelection: YES];
        [browser tile];
        CHECK([browser rowHeight] == 17);

        [browser loadColumnZero];
        CHECK([[browser parentForItemsInColumn: 0] isEqual: @"Root"]);
        CHECK([[browser itemAtRow: 0 inColumn: 0] isEqual: @"Folder"]);
        CHECK([[browser itemAtRow: 1 inColumn: 0] isEqual: @"File"]);
        CHECK([browser itemAtRow: 2 inColumn: 0] == nil);
        CHECK(NSHeight([browser frameOfRow: 0 inColumn: 0]) == 17);

        NSBrowserCell *cell = [[browser matrixInColumn: 0] cellAtRow: 0 column: 0];
        CHECK([[cell objectValue] isEqual: @"Label: Folder"] && ![cell isLeaf]);

        [browser setRowHeight: 17.1];
        CHECK(fabs([browser rowHeight] - 17.1) < 0.001 && NSHeight([browser frameOfRow: 0 inColumn: 0]) == 17);
        [browser setRowHeight: 17.9];
        CHECK(NSHeight([browser frameOfRow: 0 inColumn: 0]) == 18);
        CHECK(raises(^{ [browser setRowHeight: 0]; }));
        CHECK(raises(^{ [browser setRowHeight: NAN]; }));
        CHECK(fabs([browser rowHeight] - 17.9) < 0.001);

        [browser selectRow: 0 inColumn: 0];
        CHECK([browser lastColumn] == 1);
        CHECK([[browser parentForItemsInColumn: 1] isEqual: @"Folder"]);
        CHECK([[browser itemAtRow: 0 inColumn: 1] isEqual: @"Child"]);

        [browser setRowHeight: 24];
        NSRect row0 = [browser frameOfRow: 0 inColumn: 0], row1 = [browser frameOfRow: 1 inColumn: 0];
        CHECK(NSHeight(row0) == 24 && fabs(NSMinY(row1) - NSMinY(row0)) == 24);
        CHECK(NSHeight([browser frameOfRow: 0 inColumn: 1]) == 24);

        [browser selectRow: 1 inColumn: 0];
        CHECK([browser lastColumn] == 0 && [browser itemAtRow: 0 inColumn: 1] == nil);

        [browser loadColumnZero];
        CHECK([[browser itemAtRow: 1 inColumn: 0] isEqual: @"File"]);
    }
    puts("PASS");
    return 0;
}

// Copyright (C) 2026 Darling Developers
//
// NSGridView arranges content views in rows and columns: the header's defaults (6 point spacing,
// bottom-leading placement, inherited row/column/cell settings), placement inheritance, padding,
// explicit sizes, hidden rows, merged cells and row/column editing. Built from the public contract.
// No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); failures++; \
} } while (0)
#define CHECK_RECT(view, wantX, wantY, wantW, wantH) do { NSRect r = [(view) frame]; \
    NSRect wanted = NSMakeRect(wantX, wantY, wantW, wantH); \
    if (!NSEqualRects(r, wanted)) { \
        fprintf(stderr, "failed line %d: frame {%g %g %g %g}, wanted {%g %g %g %g}\n", __LINE__, \
                r.origin.x, r.origin.y, r.size.width, r.size.height, wanted.origin.x, wanted.origin.y, \
                wanted.size.width, wanted.size.height); \
        failures++; \
    } } while (0)

static NSView *box(CGFloat width, CGFloat height) {
    return [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, width, height)] autorelease];
}

static void arrange(NSGridView *grid) {
    [grid setFrameSize: [grid intrinsicContentSize]];
    [grid layout];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSView *a = box(40, 10), *b = box(20, 30), *c = box(10, 10);
        NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ a, b ], @[ c, [NSGridCell emptyContentView] ] ]];

        CHECK([grid numberOfRows] == 2 && [grid numberOfColumns] == 2);
        CHECK([grid rowSpacing] == 6 && [grid columnSpacing] == 6);
        CHECK([grid xPlacement] == NSGridCellPlacementLeading);
        CHECK([grid yPlacement] == NSGridCellPlacementBottom);
        CHECK([grid rowAlignment] == NSGridRowAlignmentNone);
        CHECK([[grid rowAtIndex: 0] yPlacement] == NSGridCellPlacementInherited);
        CHECK([[grid columnAtIndex: 0] width] == NSGridViewSizeForContent);
        CHECK([[grid cellAtColumnIndex: 0 rowIndex: 0] xPlacement] == NSGridCellPlacementInherited);
        CHECK([[grid cellAtColumnIndex: 1 rowIndex: 1] contentView] == nil);
        CHECK([[grid cellForView: b] row] == [grid rowAtIndex: 0]);
        CHECK([[grid cellForView: b] column] == [grid columnAtIndex: 1]);
        CHECK([[grid rowAtIndex: 1] gridView] == grid && [[grid rowAtIndex: 0] numberOfCells] == 2);
        CHECK([a superview] == grid);

        // Columns 40 and 20 wide, rows 30 and 10 high, 6 points apart; bottom-leading in each area.
        arrange(grid);
        CHECK(NSEqualSizes([grid frame].size, NSMakeSize(66, 46)));
        CHECK_RECT(a, 0, 16, 40, 10);
        CHECK_RECT(b, 46, 16, 20, 30);
        CHECK_RECT(c, 0, 0, 10, 10);

        // A cell's own placement wins over its column's, which wins over the grid's.
        [[grid columnAtIndex: 0] setXPlacement: NSGridCellPlacementTrailing];
        [[grid cellForView: c] setXPlacement: NSGridCellPlacementCenter];
        [[grid rowAtIndex: 0] setYPlacement: NSGridCellPlacementTop];
        arrange(grid);
        CHECK_RECT(a, 0, 36, 40, 10);
        CHECK_RECT(c, 15, 0, 10, 10);
        [[grid cellForView: c] setXPlacement: NSGridCellPlacementFill];
        arrange(grid);
        CHECK_RECT(c, 0, 0, 40, 10);

        // Padding adds to the spacing; an explicit width replaces the content width.
        [[grid columnAtIndex: 1] setLeadingPadding: 4];
        [[grid columnAtIndex: 1] setWidth: 50];
        arrange(grid);
        CHECK([grid frame].size.width == 40 + 6 + 4 + 50);
        CHECK_RECT(b, 50, 16, 20, 30);

        // A hidden row takes no room and hides its content views until it is shown again.
        [[grid rowAtIndex: 0] setHidden: YES];
        arrange(grid);
        CHECK([grid frame].size.height == 10);
        CHECK([a isHidden] && [b isHidden] && ![c isHidden]);
        [[grid rowAtIndex: 0] setHidden: NO];
        arrange(grid);
        CHECK(![a isHidden] && ![b isHidden]);

        // Rows and columns can be inserted, moved and removed; views beyond the columns add columns.
        NSView *d = box(5, 5), *e = box(5, 5), *f = box(5, 5);
        NSGridRow *row = [grid insertRowAtIndex: 1 withViews: @[ d, e, f ]];
        CHECK([grid numberOfRows] == 3 && [grid numberOfColumns] == 3);
        CHECK([grid indexOfRow: row] == 1 && [[grid cellForView: f] column] == [grid columnAtIndex: 2]);
        CHECK([[grid cellAtColumnIndex: 2 rowIndex: 0] contentView] == nil);
        [grid moveRowAtIndex: 1 toIndex: 2];
        CHECK([grid indexOfRow: row] == 2 && [[grid cellAtColumnIndex: 0 rowIndex: 2] contentView] == d);
        [grid moveColumnAtIndex: 2 toIndex: 0];
        CHECK([[grid cellAtColumnIndex: 0 rowIndex: 2] contentView] == f);
        [grid removeColumnAtIndex: 0];
        CHECK([grid numberOfColumns] == 2 && [f superview] == nil);
        [grid removeRowAtIndex: 2];
        CHECK([grid numberOfRows] == 2 && [d superview] == nil && [row gridView] == nil);

        // A merged area is one cell: the top-leading one, which keeps its view and spans the area.
        NSGridView *merged = [NSGridView gridViewWithViews: @[ @[ box(10, 10), box(10, 10) ], @[ box(30, 10), box(10, 10) ] ]];
        NSView *top = [[merged cellAtColumnIndex: 0 rowIndex: 0] contentView];
        NSView *lost = [[merged cellAtColumnIndex: 1 rowIndex: 0] contentView];
        [merged mergeCellsInHorizontalRange: NSMakeRange(0, 2) verticalRange: NSMakeRange(0, 1)];
        CHECK([merged cellAtColumnIndex: 1 rowIndex: 0] == [merged cellAtColumnIndex: 0 rowIndex: 0]);
        CHECK([lost superview] == nil);
        [[merged cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementFill];
        arrange(merged);
        CHECK_RECT(top, 0, 16, 46, 10);

        // Out-of-range cells raise.
        BOOL raised = NO;
        @try {
            [grid cellAtColumnIndex: 5 rowIndex: 0];
        } @catch (NSException *exception) {
            raised = [[exception name] isEqual: NSRangeException];
        }
        CHECK(raised);
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}

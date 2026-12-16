/*
 * Copyright (C) 2026 Darling Developers
 */
#import <AppKit/NSGridView.h>

const CGFloat NSGridViewSizeForContent = 0;

// Defaults, from the public header: the grid places content bottom-leading
// without baseline alignment, with 6 points between rows and between columns;
// rows, columns and cells inherit; sizes fit the content; padding is 0.
static const CGFloat DefaultSpacing = 6;

@interface NSGridCell ()
- (instancetype) _initWithRow: (NSGridRow *) row column: (NSGridColumn *) column;
- (void) _setContentViewWithoutLayout: (NSView *) view;
@end

@interface NSGridRow ()
- (instancetype) _initWithGridView: (NSGridView *) grid;
- (void) _detach;
@end

@interface NSGridColumn ()
- (instancetype) _initWithGridView: (NSGridView *) grid;
- (void) _detach;
@end

@interface NSGridView ()
- (void) _gridChanged;
- (NSInteger) _indexOfCell: (NSGridCell *) cell;
- (NSArray *) _cellsInRow: (NSInteger) row;
- (NSArray *) _cellsInColumn: (NSInteger) column;
@end

static NSGridView *gridOfCell(NSGridCell *cell) {
    return [NS_EXTRA(NSGridCell, cell)->_row gridView];
}

#pragma mark - NSGridCell

@implementation NSGridCell

+ (NSView *) emptyContentView {
    static NSView *empty;
    static dispatch_once_t once;

    dispatch_once(&once, ^{
        empty = [[NSView alloc] initWithFrame: NSZeroRect];
    });
    return empty;
}

- (instancetype) _initWithRow: (NSGridRow *) row column: (NSGridColumn *) column {
    if ((self = [super init]) == nil)
        return nil;
    NS_EXTRA(NSGridCell, self)->_row = row;
    NS_EXTRA(NSGridCell, self)->_column = column;
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    return [super init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSGridCell, self)) {
        [NS_EXTRA(NSGridCell, self)->_contentView release];
        [NS_EXTRA(NSGridCell, self)->_customPlacementConstraints release];
    }
    [super dealloc];
}

- (NSGridRow *) row {
    return NS_EXTRA(NSGridCell, self)->_row;
}

- (NSGridColumn *) column {
    return NS_EXTRA(NSGridCell, self)->_column;
}

- (NSView *) contentView {
    return NS_EXTRA(NSGridCell, self)->_contentView;
}

// The grid owns its cells' content views as subviews.
- (void) _setContentViewWithoutLayout: (NSView *) view {
    NSGridView *grid = gridOfCell(self);
    NSView *old = NS_EXTRA(NSGridCell, self)->_contentView;

    if (view == [NSGridCell emptyContentView])
        view = nil;
    if (view == old)
        return;
    if (old != nil && [old superview] == grid)
        [old removeFromSuperview];
    if (old != nil && NS_EXTRA(NSGridCell, self)->_customPlacementConstraints != nil)
        [NSLayoutConstraint deactivateConstraints: NS_EXTRA(NSGridCell, self)->_customPlacementConstraints];
    NS_EXTRA(NSGridCell, self)->_contentView = [view retain];
    NS_EXTRA(NSGridCell, self)->_hiddenByGrid = NO;
    NS_EXTRA(NSGridCell, self)->_placedSize = NSMakeSize(-1, -1);
    [old release];
    if (view != nil && grid != nil) {
        [view setTranslatesAutoresizingMaskIntoConstraints: NO];
        [grid addSubview: view];
    }
}

- (void) setContentView: (NSView *) view {
    [self _setContentViewWithoutLayout: view];
    [gridOfCell(self) _gridChanged];
}

- (NSGridCellPlacement) xPlacement {
    return NS_EXTRA(NSGridCell, self)->_xPlacement;
}

- (void) setXPlacement: (NSGridCellPlacement) placement {
    NS_EXTRA(NSGridCell, self)->_xPlacement = placement;
    [gridOfCell(self) _gridChanged];
}

- (NSGridCellPlacement) yPlacement {
    return NS_EXTRA(NSGridCell, self)->_yPlacement;
}

- (void) setYPlacement: (NSGridCellPlacement) placement {
    NS_EXTRA(NSGridCell, self)->_yPlacement = placement;
    [gridOfCell(self) _gridChanged];
}

- (NSGridRowAlignment) rowAlignment {
    return NS_EXTRA(NSGridCell, self)->_rowAlignment;
}

- (void) setRowAlignment: (NSGridRowAlignment) alignment {
    NS_EXTRA(NSGridCell, self)->_rowAlignment = alignment;
    [gridOfCell(self) _gridChanged];
}

- (NSArray *) customPlacementConstraints {
    NSArray *constraints = NS_EXTRA(NSGridCell, self)->_customPlacementConstraints;

    return constraints != nil ? constraints : [NSArray array];
}

- (void) setCustomPlacementConstraints: (NSArray *) constraints {
    NSArray *old = NS_EXTRA(NSGridCell, self)->_customPlacementConstraints;

    if (old != nil)
        [NSLayoutConstraint deactivateConstraints: old];
    NS_EXTRA(NSGridCell, self)->_customPlacementConstraints = [constraints copy];
    [old release];
    [gridOfCell(self) _gridChanged];
}

@end

#pragma mark - NSGridRow

@implementation NSGridRow

- (instancetype) _initWithGridView: (NSGridView *) grid {
    if ((self = [super init]) == nil)
        return nil;
    NS_EXTRA(NSGridRow, self)->_gridView = grid;
    NS_EXTRA(NSGridRow, self)->_height = NSGridViewSizeForContent;
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    return [self _initWithGridView: nil];
}

- (void) encodeWithCoder: (NSCoder *) coder {
}

- (NSGridView *) gridView {
    return NS_EXTRA(NSGridRow, self)->_gridView;
}

- (void) _detach {
    NS_EXTRA(NSGridRow, self)->_gridView = nil;
}

- (NSInteger) numberOfCells {
    return [NS_EXTRA(NSGridRow, self)->_gridView numberOfColumns];
}

- (NSGridCell *) cellAtIndex: (NSInteger) index {
    NSGridView *grid = NS_EXTRA(NSGridRow, self)->_gridView;

    return [grid cellAtColumnIndex: index rowIndex: [grid indexOfRow: self]];
}

- (void) mergeCellsInRange: (NSRange) range {
    NSGridView *grid = NS_EXTRA(NSGridRow, self)->_gridView;

    [grid mergeCellsInHorizontalRange: range verticalRange: NSMakeRange([grid indexOfRow: self], 1)];
}

#define GRID_PART_PROPERTY(cls, type, getter, setter, ivar)                    \
    -(type) getter {                                                           \
        return NS_EXTRA(cls, self)->ivar;                                      \
    }                                                                          \
    -(void) setter: (type) value {                                             \
        NS_EXTRA(cls, self)->ivar = value;                                     \
        [NS_EXTRA(cls, self)->_gridView _gridChanged];                         \
    }

GRID_PART_PROPERTY(NSGridRow, NSGridCellPlacement, yPlacement, setYPlacement, _yPlacement)
GRID_PART_PROPERTY(NSGridRow, NSGridRowAlignment, rowAlignment, setRowAlignment, _rowAlignment)
GRID_PART_PROPERTY(NSGridRow, CGFloat, height, setHeight, _height)
GRID_PART_PROPERTY(NSGridRow, CGFloat, topPadding, setTopPadding, _topPadding)
GRID_PART_PROPERTY(NSGridRow, CGFloat, bottomPadding, setBottomPadding, _bottomPadding)
GRID_PART_PROPERTY(NSGridRow, BOOL, isHidden, setHidden, _hidden)

@end

#pragma mark - NSGridColumn

@implementation NSGridColumn

- (instancetype) _initWithGridView: (NSGridView *) grid {
    if ((self = [super init]) == nil)
        return nil;
    NS_EXTRA(NSGridColumn, self)->_gridView = grid;
    NS_EXTRA(NSGridColumn, self)->_width = NSGridViewSizeForContent;
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    return [self _initWithGridView: nil];
}

- (void) encodeWithCoder: (NSCoder *) coder {
}

- (NSGridView *) gridView {
    return NS_EXTRA(NSGridColumn, self)->_gridView;
}

- (void) _detach {
    NS_EXTRA(NSGridColumn, self)->_gridView = nil;
}

- (NSInteger) numberOfCells {
    return [NS_EXTRA(NSGridColumn, self)->_gridView numberOfRows];
}

- (NSGridCell *) cellAtIndex: (NSInteger) index {
    NSGridView *grid = NS_EXTRA(NSGridColumn, self)->_gridView;

    return [grid cellAtColumnIndex: [grid indexOfColumn: self] rowIndex: index];
}

- (void) mergeCellsInRange: (NSRange) range {
    NSGridView *grid = NS_EXTRA(NSGridColumn, self)->_gridView;

    [grid mergeCellsInHorizontalRange: NSMakeRange([grid indexOfColumn: self], 1) verticalRange: range];
}

GRID_PART_PROPERTY(NSGridColumn, NSGridCellPlacement, xPlacement, setXPlacement, _xPlacement)
GRID_PART_PROPERTY(NSGridColumn, CGFloat, width, setWidth, _width)
GRID_PART_PROPERTY(NSGridColumn, CGFloat, leadingPadding, setLeadingPadding, _leadingPadding)
GRID_PART_PROPERTY(NSGridColumn, CGFloat, trailingPadding, setTrailingPadding, _trailingPadding)
GRID_PART_PROPERTY(NSGridColumn, BOOL, isHidden, setHidden, _hidden)

@end

#pragma mark - NSGridView

// One axis of the arrangement: for each row (or column), where its area starts
// and how long it is, measured from the top (or leading) edge.
typedef struct {
    CGFloat *start;
    CGFloat *length;
    CGFloat total;
} GridTrack;

@implementation NSGridView

static void setUpGrid(NSGridView *grid) {
    NS_EXTRA(NSGridView, grid)->_rows = [[NSMutableArray alloc] init];
    NS_EXTRA(NSGridView, grid)->_columns = [[NSMutableArray alloc] init];
    NS_EXTRA(NSGridView, grid)->_cells = [[NSMutableArray alloc] init];
    NS_EXTRA(NSGridView, grid)->_xPlacement = NSGridCellPlacementLeading;
    NS_EXTRA(NSGridView, grid)->_yPlacement = NSGridCellPlacementBottom;
    NS_EXTRA(NSGridView, grid)->_rowAlignment = NSGridRowAlignmentNone;
    NS_EXTRA(NSGridView, grid)->_rowSpacing = DefaultSpacing;
    NS_EXTRA(NSGridView, grid)->_columnSpacing = DefaultSpacing;
}

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) != nil)
        setUpGrid(self);
    return self;
}

// The archived rows and cells are not decoded; the decoded subviews keep their frames.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil)
        setUpGrid(self);
    return self;
}

+ (instancetype) gridViewWithNumberOfColumns: (NSInteger) columnCount rows: (NSInteger) rowCount {
    NSGridView *grid = [[[self alloc] initWithFrame: NSZeroRect] autorelease];
    NSInteger i;

    for (i = 0; i < columnCount; i++)
        [grid addColumnWithViews: [NSArray array]];
    for (i = 0; i < rowCount; i++)
        [grid addRowWithViews: [NSArray array]];
    return grid;
}

+ (instancetype) gridViewWithViews: (NSArray *) rows {
    NSGridView *grid = [[[self alloc] initWithFrame: NSZeroRect] autorelease];

    for (NSArray *views in rows)
        [grid addRowWithViews: views];
    return grid;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSGridView, self)) {
        [NS_EXTRA(NSGridView, self)->_rows makeObjectsPerformSelector: @selector(_detach)];
        [NS_EXTRA(NSGridView, self)->_columns makeObjectsPerformSelector: @selector(_detach)];
        [NS_EXTRA(NSGridView, self)->_rows release];
        [NS_EXTRA(NSGridView, self)->_columns release];
        [NS_EXTRA(NSGridView, self)->_cells release];
    }
    [super dealloc];
}

- (void) _gridChanged {
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout: YES];
}

#pragma mark Rows, columns and cells

- (NSInteger) numberOfRows {
    return [NS_EXTRA(NSGridView, self)->_rows count];
}

- (NSInteger) numberOfColumns {
    return [NS_EXTRA(NSGridView, self)->_columns count];
}

- (NSGridRow *) rowAtIndex: (NSInteger) index {
    return [NS_EXTRA(NSGridView, self)->_rows objectAtIndex: index];
}

- (NSInteger) indexOfRow: (NSGridRow *) row {
    return [NS_EXTRA(NSGridView, self)->_rows indexOfObjectIdenticalTo: row];
}

- (NSGridColumn *) columnAtIndex: (NSInteger) index {
    return [NS_EXTRA(NSGridView, self)->_columns objectAtIndex: index];
}

- (NSInteger) indexOfColumn: (NSGridColumn *) column {
    return [NS_EXTRA(NSGridView, self)->_columns indexOfObjectIdenticalTo: column];
}

// A cell inside a merged area stands for the area's top-leading cell.
- (NSGridCell *) cellAtColumnIndex: (NSInteger) columnIndex rowIndex: (NSInteger) rowIndex {
    NSInteger columns = [self numberOfColumns];

    if (columnIndex < 0 || columnIndex >= columns || rowIndex < 0 || rowIndex >= [self numberOfRows])
        [NSException raise: NSRangeException
                    format: @"-[NSGridView cellAtColumnIndex:rowIndex:]: (%ld, %ld) is outside the grid",
                            (long) columnIndex, (long) rowIndex];
    NSGridCell *cell = [NS_EXTRA(NSGridView, self)->_cells objectAtIndex: rowIndex * columns + columnIndex];
    NSGridCell *head = NS_EXTRA(NSGridCell, cell)->_mergeHead;

    return head != nil ? head : cell;
}

- (NSGridCell *) cellForView: (NSView *) view {
    for (; view != nil && view != self; view = [view superview])
        for (NSGridCell *cell in NS_EXTRA(NSGridView, self)->_cells)
            if (NS_EXTRA(NSGridCell, cell)->_contentView == view)
                return cell;
    return nil;
}

- (NSInteger) _indexOfCell: (NSGridCell *) cell {
    return [NS_EXTRA(NSGridView, self)->_cells indexOfObjectIdenticalTo: cell];
}

- (NSArray *) _cellsInRow: (NSInteger) row {
    NSInteger columns = [self numberOfColumns];

    return [NS_EXTRA(NSGridView, self)->_cells subarrayWithRange: NSMakeRange(row * columns, columns)];
}

- (NSArray *) _cellsInColumn: (NSInteger) column {
    NSMutableArray *cells = [NSMutableArray array];
    NSInteger row, rows = [self numberOfRows], columns = [self numberOfColumns];

    for (row = 0; row < rows; row++)
        [cells addObject: [NS_EXTRA(NSGridView, self)->_cells objectAtIndex: row * columns + column]];
    return cells;
}

static void checkIndex(NSInteger index, NSInteger limit, SEL selector) {
    if (index < 0 || index > limit)
        [NSException raise: NSRangeException format: @"-[NSGridView %@]: index %ld beyond bounds %ld",
                                                      NSStringFromSelector(selector), (long) index, (long) limit];
}

- (NSGridRow *) addRowWithViews: (NSArray *) views {
    return [self insertRowAtIndex: [self numberOfRows] withViews: views];
}

// Views beyond the existing columns add columns.
- (NSGridRow *) insertRowAtIndex: (NSInteger) index withViews: (NSArray *) views {
    NSMutableArray *cells = NS_EXTRA(NSGridView, self)->_cells;
    NSInteger column, columns;

    checkIndex(index, [self numberOfRows], _cmd);
    while ([self numberOfColumns] < (NSInteger) [views count])
        [self insertColumnAtIndex: [self numberOfColumns] withViews: [NSArray array]];
    columns = [self numberOfColumns];

    NSGridRow *row = [[[NSGridRow alloc] _initWithGridView: self] autorelease];
    [NS_EXTRA(NSGridView, self)->_rows insertObject: row atIndex: index];
    for (column = 0; column < columns; column++) {
        NSGridCell *cell = [[NSGridCell alloc] _initWithRow: row column: [self columnAtIndex: column]];

        [cells insertObject: cell atIndex: index * columns + column];
        [cell release];
        if (column < (NSInteger) [views count])
            [cell _setContentViewWithoutLayout: [views objectAtIndex: column]];
    }
    [self _gridChanged];
    return row;
}

- (void) _removeContentOfCells: (NSArray *) cells {
    for (NSGridCell *cell in cells)
        [cell _setContentViewWithoutLayout: nil];
}

- (void) removeRowAtIndex: (NSInteger) index {
    NSInteger columns = [self numberOfColumns];

    checkIndex(index, [self numberOfRows] - 1, _cmd);
    [self _removeContentOfCells: [self _cellsInRow: index]];
    [NS_EXTRA(NSGridView, self)->_cells removeObjectsInRange: NSMakeRange(index * columns, columns)];
    [[self rowAtIndex: index] _detach];
    [NS_EXTRA(NSGridView, self)->_rows removeObjectAtIndex: index];
    [self _gridChanged];
}

- (void) moveRowAtIndex: (NSInteger) fromIndex toIndex: (NSInteger) toIndex {
    NSMutableArray *cells = NS_EXTRA(NSGridView, self)->_cells;
    NSMutableArray *rows = NS_EXTRA(NSGridView, self)->_rows;
    NSInteger columns = [self numberOfColumns];

    checkIndex(fromIndex, [self numberOfRows] - 1, _cmd);
    checkIndex(toIndex, [self numberOfRows] - 1, _cmd);

    NSArray *moved = [self _cellsInRow: fromIndex];
    NSGridRow *row = [[rows objectAtIndex: fromIndex] retain];
    [cells removeObjectsInRange: NSMakeRange(fromIndex * columns, columns)];
    [cells replaceObjectsInRange: NSMakeRange(toIndex * columns, 0) withObjectsFromArray: moved];
    [rows removeObjectAtIndex: fromIndex];
    [rows insertObject: row atIndex: toIndex];
    [row release];
    [self _gridChanged];
}

- (NSGridColumn *) addColumnWithViews: (NSArray *) views {
    return [self insertColumnAtIndex: [self numberOfColumns] withViews: views];
}

// Views beyond the existing rows add rows.
- (NSGridColumn *) insertColumnAtIndex: (NSInteger) index withViews: (NSArray *) views {
    NSMutableArray *cells = NS_EXTRA(NSGridView, self)->_cells;
    NSInteger row, rows;

    checkIndex(index, [self numberOfColumns], _cmd);

    NSGridColumn *column = [[[NSGridColumn alloc] _initWithGridView: self] autorelease];
    NSInteger columns = [self numberOfColumns] + 1;
    [NS_EXTRA(NSGridView, self)->_columns insertObject: column atIndex: index];
    rows = [self numberOfRows];
    for (row = 0; row < rows; row++) {
        NSGridCell *cell = [[NSGridCell alloc] _initWithRow: [self rowAtIndex: row] column: column];

        [cells insertObject: cell atIndex: row * columns + index];
        [cell release];
    }
    while ([self numberOfRows] < (NSInteger) [views count])
        [self insertRowAtIndex: [self numberOfRows] withViews: [NSArray array]];
    for (row = 0; row < (NSInteger) [views count]; row++)
        [[cells objectAtIndex: row * columns + index] _setContentViewWithoutLayout: [views objectAtIndex: row]];
    [self _gridChanged];
    return column;
}

- (void) removeColumnAtIndex: (NSInteger) index {
    NSMutableArray *cells = NS_EXTRA(NSGridView, self)->_cells;
    NSInteger row, columns = [self numberOfColumns];

    checkIndex(index, columns - 1, _cmd);
    [self _removeContentOfCells: [self _cellsInColumn: index]];
    for (row = [self numberOfRows] - 1; row >= 0; row--)
        [cells removeObjectAtIndex: row * columns + index];
    [[self columnAtIndex: index] _detach];
    [NS_EXTRA(NSGridView, self)->_columns removeObjectAtIndex: index];
    [self _gridChanged];
}

- (void) moveColumnAtIndex: (NSInteger) fromIndex toIndex: (NSInteger) toIndex {
    NSMutableArray *cells = NS_EXTRA(NSGridView, self)->_cells;
    NSMutableArray *columns = NS_EXTRA(NSGridView, self)->_columns;
    NSInteger row, count = [self numberOfColumns];

    checkIndex(fromIndex, count - 1, _cmd);
    checkIndex(toIndex, count - 1, _cmd);
    for (row = 0; row < [self numberOfRows]; row++) {
        NSGridCell *cell = [[cells objectAtIndex: row * count + fromIndex] retain];

        [cells removeObjectAtIndex: row * count + fromIndex];
        [cells insertObject: cell atIndex: row * count + toIndex];
        [cell release];
    }

    NSGridColumn *column = [[columns objectAtIndex: fromIndex] retain];
    [columns removeObjectAtIndex: fromIndex];
    [columns insertObject: column atIndex: toIndex];
    [column release];
    [self _gridChanged];
}

// The top-leading cell covers the area; the others give up their content and point to it.
- (void) mergeCellsInHorizontalRange: (NSRange) hRange verticalRange: (NSRange) vRange {
    NSInteger row, column, columns = [self numberOfColumns];

    if (hRange.length == 0 || vRange.length == 0)
        return;
    if (NSMaxRange(hRange) > (NSUInteger) columns || NSMaxRange(vRange) > (NSUInteger) [self numberOfRows])
        [NSException raise: NSRangeException format: @"-[NSGridView %@]: range outside the grid",
                                                      NSStringFromSelector(_cmd)];

    NSArray *cells = NS_EXTRA(NSGridView, self)->_cells;
    NSGridCell *head = [cells objectAtIndex: vRange.location * columns + hRange.location];
    NS_EXTRA(NSGridCell, head)->_mergeHead = nil;
    for (row = vRange.location; row < (NSInteger) NSMaxRange(vRange); row++)
        for (column = hRange.location; column < (NSInteger) NSMaxRange(hRange); column++) {
            NSGridCell *cell = [cells objectAtIndex: row * columns + column];

            if (cell == head)
                continue;
            [cell _setContentViewWithoutLayout: nil];
            NS_EXTRA(NSGridCell, cell)->_mergeHead = head;
        }
    [self _gridChanged];
}

#pragma mark Settings

#define GRID_PROPERTY(type, getter, setter, ivar)                              \
    -(type) getter {                                                           \
        return NS_EXTRA(NSGridView, self)->ivar;                               \
    }                                                                          \
    -(void) setter: (type) value {                                             \
        NS_EXTRA(NSGridView, self)->ivar = value;                              \
        [self _gridChanged];                                                   \
    }

GRID_PROPERTY(NSGridCellPlacement, xPlacement, setXPlacement, _xPlacement)
GRID_PROPERTY(NSGridCellPlacement, yPlacement, setYPlacement, _yPlacement)
GRID_PROPERTY(NSGridRowAlignment, rowAlignment, setRowAlignment, _rowAlignment)
GRID_PROPERTY(CGFloat, rowSpacing, setRowSpacing, _rowSpacing)
GRID_PROPERTY(CGFloat, columnSpacing, setColumnSpacing, _columnSpacing)

#pragma mark Arrangement

static NSGridCellPlacement resolvedPlacement(NSGridCellPlacement cell, NSGridCellPlacement part,
                                             NSGridCellPlacement grid, NSGridCellPlacement fallback) {
    if (cell != NSGridCellPlacementInherited)
        return cell;
    if (part != NSGridCellPlacementInherited)
        return part;
    return grid != NSGridCellPlacementInherited ? grid : fallback;
}

- (NSGridCellPlacement) _xPlacementOfCell: (NSGridCell *) cell {
    return resolvedPlacement([cell xPlacement], [[cell column] xPlacement], [self xPlacement],
                             NSGridCellPlacementLeading);
}

- (NSGridCellPlacement) _yPlacementOfCell: (NSGridCell *) cell {
    return resolvedPlacement([cell yPlacement], [[cell row] yPlacement], [self yPlacement],
                             NSGridCellPlacementBottom);
}

- (NSGridRowAlignment) _rowAlignmentOfCell: (NSGridCell *) cell {
    NSGridRowAlignment alignment = [cell rowAlignment];

    if (alignment == NSGridRowAlignmentInherited)
        alignment = [[cell row] rowAlignment];
    if (alignment == NSGridRowAlignmentInherited)
        alignment = [self rowAlignment];
    return alignment == NSGridRowAlignmentInherited ? NSGridRowAlignmentNone : alignment;
}

// A view without an intrinsic size takes the size its constraints give it, else keeps the size it has.
// The size the grid gave it last time does not count: the view keeps the size it had before.
static NSSize naturalSize(NSGridCell *cell) {
    NSView *view = [cell contentView];
    NSSize intrinsic = [view intrinsicContentSize];
    NSSize frame = [view frame].size;

    if (!NSEqualSizes(frame, NS_EXTRA(NSGridCell, cell)->_placedSize))
        NS_EXTRA(NSGridCell, cell)->_ownSize = frame;
    frame = NS_EXTRA(NSGridCell, cell)->_ownSize;

    if ((intrinsic.width == NSViewNoIntrinsicMetric || intrinsic.height == NSViewNoIntrinsicMetric) &&
        [[view constraints] count] > 0)
        frame = [view fittingSize];

    return NSMakeSize(intrinsic.width != NSViewNoIntrinsicMetric ? intrinsic.width : frame.width,
                      intrinsic.height != NSViewNoIntrinsicMetric ? intrinsic.height : frame.height);
}

// The distance from a view's top to the baseline its row aligns.
static CGFloat ascentOf(NSView *view, NSGridRowAlignment alignment, NSSize size) {
    if (alignment == NSGridRowAlignmentLastBaseline)
        return size.height - [view lastBaselineOffsetFromBottom];
    return [view firstBaselineOffsetFromTop];
}

// The cells that own their area (not covered by a merge), with a content view.
- (BOOL) _isPlacedCell: (NSGridCell *) cell {
    return NS_EXTRA(NSGridCell, cell)->_mergeHead == nil && [cell contentView] != nil &&
           ![[cell row] isHidden] && ![[cell column] isHidden];
}

// The area a cell covers: itself, or the rows and columns of the cells merged into it.
- (void) _spanOfCell: (NSGridCell *) cell rows: (NSRange *) rows columns: (NSRange *) columns {
    NSArray *cells = NS_EXTRA(NSGridView, self)->_cells;
    NSInteger count = [self numberOfColumns], index = [self _indexOfCell: cell], i, n = [cells count];
    NSInteger lastRow = index / count, lastColumn = index % count;

    for (i = index + 1; i < n; i++)
        if (NS_EXTRA(NSGridCell, (NSGridCell *) [cells objectAtIndex: i])->_mergeHead == cell) {
            lastRow = MAX(lastRow, i / count);
            lastColumn = MAX(lastColumn, i % count);
        }
    *rows = NSMakeRange(index / count, lastRow - index / count + 1);
    *columns = NSMakeRange(index % count, lastColumn - index % count + 1);
}

// Hidden rows and columns take no room, padding or spacing.
static void layOutTrack(GridTrack *track, NSInteger count, CGFloat spacing, BOOL (^hidden)(NSInteger),
                        CGFloat (^before)(NSInteger), CGFloat (^after)(NSInteger)) {
    NSInteger i;
    BOOL first = YES;
    CGFloat position = 0;

    for (i = 0; i < count; i++) {
        if (hidden(i)) {
            track->start[i] = position;
            track->length[i] = 0;
            continue;
        }
        if (!first)
            position += spacing;
        first = NO;
        position += before(i);
        track->start[i] = position;
        position += track->length[i] + after(i);
    }
    track->total = position;
}

// Grows the last visible row or column of a span until the span holds the length.
static void stretchSpan(GridTrack *track, NSRange span, CGFloat needed, BOOL (^hidden)(NSInteger)) {
    NSInteger i, last = -1;
    CGFloat have = 0;

    for (i = span.location; i < (NSInteger) NSMaxRange(span); i++)
        if (!hidden(i)) {
            have += track->length[i];
            last = i;
        }
    // The spacing between spanned rows or columns is ignored, so a merged area may get slightly more room.
    if (last >= 0 && have < needed)
        track->length[last] += needed - have;
}

- (void) _measureColumns: (GridTrack *) columns rows: (GridTrack *) rows {
    NSArray *cells = NS_EXTRA(NSGridView, self)->_cells;
    NSInteger rowCount = [self numberOfRows], columnCount = [self numberOfColumns], r, c;
    CGFloat ascent[rowCount], descent[rowCount];
    BOOL (^rowHidden)(NSInteger) = ^BOOL(NSInteger i) { return [[self rowAtIndex: i] isHidden]; };
    BOOL (^columnHidden)(NSInteger) = ^BOOL(NSInteger i) { return [[self columnAtIndex: i] isHidden]; };

    for (c = 0; c < columnCount; c++)
        columns->length[c] = 0;
    for (r = 0; r < rowCount; r++)
        rows->length[r] = ascent[r] = descent[r] = 0;

    for (NSGridCell *cell in cells) {
        if (![self _isPlacedCell: cell])
            continue;

        NSRange rowSpan, columnSpan;
        NSView *view = [cell contentView];
        NSSize size = naturalSize(cell);
        NSGridRowAlignment alignment = [self _rowAlignmentOfCell: cell];
        [self _spanOfCell: cell rows: &rowSpan columns: &columnSpan];
        r = rowSpan.location;
        c = columnSpan.location;
        if (columnSpan.length == 1 && [self _xPlacementOfCell: cell] != NSGridCellPlacementNone)
            columns->length[c] = MAX(columns->length[c], size.width);
        if (rowSpan.length > 1 || [self _yPlacementOfCell: cell] == NSGridCellPlacementNone)
            continue;
        if (alignment == NSGridRowAlignmentNone) {
            rows->length[r] = MAX(rows->length[r], size.height);
            continue;
        }
        CGFloat above = ascentOf(view, alignment, size);
        ascent[r] = MAX(ascent[r], above);
        descent[r] = MAX(descent[r], size.height - above);
    }
    for (r = 0; r < rowCount; r++)
        rows->length[r] = MAX(rows->length[r], ascent[r] + descent[r]);

    // Explicit sizes win over the content.
    for (c = 0; c < columnCount; c++)
        if ([[self columnAtIndex: c] width] != NSGridViewSizeForContent)
            columns->length[c] = [[self columnAtIndex: c] width];
    for (r = 0; r < rowCount; r++)
        if ([[self rowAtIndex: r] height] != NSGridViewSizeForContent)
            rows->length[r] = [[self rowAtIndex: r] height];

    for (NSGridCell *cell in cells) {
        if (![self _isPlacedCell: cell])
            continue;

        NSRange rowSpan, columnSpan;
        NSSize size = naturalSize(cell);
        [self _spanOfCell: cell rows: &rowSpan columns: &columnSpan];
        if (columnSpan.length > 1)
            stretchSpan(columns, columnSpan, size.width, columnHidden);
        if (rowSpan.length > 1)
            stretchSpan(rows, rowSpan, size.height, rowHidden);
    }

    layOutTrack(columns, columnCount, [self columnSpacing], columnHidden,
                ^CGFloat(NSInteger i) { return [[self columnAtIndex: i] leadingPadding]; },
                ^CGFloat(NSInteger i) { return [[self columnAtIndex: i] trailingPadding]; });
    layOutTrack(rows, rowCount, [self rowSpacing], rowHidden,
                ^CGFloat(NSInteger i) { return [[self rowAtIndex: i] topPadding]; },
                ^CGFloat(NSInteger i) { return [[self rowAtIndex: i] bottomPadding]; });
}

- (NSSize) intrinsicContentSize {
    NSInteger rowCount = [self numberOfRows], columnCount = [self numberOfColumns];

    // An empty grid, like a decoded one (its rows are not decoded), has no size of its own.
    if (rowCount == 0 || columnCount == 0)
        return NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric);

    CGFloat columnStart[columnCount], columnLength[columnCount], rowStart[rowCount], rowLength[rowCount];
    GridTrack columns = { columnStart, columnLength, 0 }, rows = { rowStart, rowLength, 0 };
    [self _measureColumns: &columns rows: &rows];
    return NSMakeSize(columns.total, rows.total);
}

// Places a length within an area along one axis; returns the start and sets the length.
static CGFloat place(NSGridCellPlacement placement, CGFloat areaStart, CGFloat areaLength, CGFloat *length) {
    switch (placement) {
    case NSGridCellPlacementFill:
        *length = areaLength;
        return areaStart;
    case NSGridCellPlacementTrailing:
        return areaStart + areaLength - *length;
    case NSGridCellPlacementCenter:
        return areaStart + (areaLength - *length) / 2;
    default:
        return areaStart;
    }
}

- (void) _placeCell: (NSGridCell *) cell
            columns: (GridTrack *) columns
               rows: (GridTrack *) rows
     baselineAscent: (CGFloat) rowAscent {
    NSView *view = [cell contentView];
    NSRect frame = [view frame];
    NSSize size = naturalSize(cell);
    NSRange rowSpan, columnSpan;
    NSGridCellPlacement x = [self _xPlacementOfCell: cell], y = [self _yPlacementOfCell: cell];
    NSGridRowAlignment alignment = [self _rowAlignmentOfCell: cell];
    BOOL rightToLeft = [self userInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft;

    [self _spanOfCell: cell rows: &rowSpan columns: &columnSpan];
    NSInteger lastColumn = NSMaxRange(columnSpan) - 1, lastRow = NSMaxRange(rowSpan) - 1;
    CGFloat areaX = columns->start[columnSpan.location];
    CGFloat areaWidth = columns->start[lastColumn] + columns->length[lastColumn] - areaX;
    CGFloat areaY = rows->start[rowSpan.location];
    CGFloat areaHeight = rows->start[lastRow] + rows->length[lastRow] - areaY;

    if (x != NSGridCellPlacementNone) {
        CGFloat width = MIN(size.width, areaWidth);
        CGFloat left = place(x, areaX, areaWidth, &width);

        frame.origin.x = rightToLeft ? columns->total - left - width : left;
        frame.size.width = width;
    }
    if (y != NSGridCellPlacementNone) {
        CGFloat height = MIN(size.height, areaHeight), top;

        // Baseline-aligned cells of a row move as one block, placed like the row's first cell.
        if (alignment != NSGridRowAlignmentNone && rowSpan.length == 1 && rowAscent >= 0) {
            height = size.height;
            top = areaY + rowAscent - ascentOf(view, alignment, size);
        } else
            top = place(y, areaY, areaHeight, &height);
        frame.origin.y = [self isFlipped] ? top : NSHeight([self bounds]) - top - height;
        frame.size.height = height;
    }
    [view setFrame: frame];
    NS_EXTRA(NSGridCell, cell)->_placedSize = frame.size;
}

- (void) _arrangeCells {
    NSArray *cells = NS_EXTRA(NSGridView, self)->_cells;
    NSInteger rowCount = [self numberOfRows], columnCount = [self numberOfColumns], r;

    if (rowCount == 0 || columnCount == 0)
        return;

    CGFloat columnStart[columnCount], columnLength[columnCount], rowStart[rowCount], rowLength[rowCount];
    CGFloat blockAscent[rowCount];
    GridTrack columns = { columnStart, columnLength, 0 }, rows = { rowStart, rowLength, 0 };
    [self _measureColumns: &columns rows: &rows];

    // Where the baseline sits in each baseline-aligned row: the block of its aligned cells is
    // placed in the row like the first of them that the grid places vertically.
    for (r = 0; r < rowCount; r++) {
        CGFloat ascent = 0, descent = 0;
        NSGridCellPlacement blockPlacement = NSGridCellPlacementNone;

        blockAscent[r] = -1;
        for (NSGridCell *cell in [self _cellsInRow: r]) {
            NSRange rowSpan, columnSpan;
            NSGridRowAlignment alignment = [self _rowAlignmentOfCell: cell];

            if (![self _isPlacedCell: cell] || alignment == NSGridRowAlignmentNone ||
                [self _yPlacementOfCell: cell] == NSGridCellPlacementNone)
                continue;
            [self _spanOfCell: cell rows: &rowSpan columns: &columnSpan];
            if (rowSpan.length != 1)
                continue;

            NSSize size = naturalSize(cell);
            CGFloat above = ascentOf([cell contentView], alignment, size);
            ascent = MAX(ascent, above);
            descent = MAX(descent, size.height - above);
            if (blockPlacement == NSGridCellPlacementNone)
                blockPlacement = [self _yPlacementOfCell: cell];
        }
        if (blockPlacement == NSGridCellPlacementNone)
            continue;

        CGFloat blockHeight = ascent + descent;
        blockAscent[r] = place(blockPlacement == NSGridCellPlacementFill ? NSGridCellPlacementTop : blockPlacement,
                               rows.start[r], rows.length[r], &blockHeight) - rows.start[r] + ascent;
    }

    for (NSGridCell *cell in cells) {
        NSView *view = [cell contentView];
        BOOL hidden = [[cell row] isHidden] || [[cell column] isHidden];
        NSArray *custom = NS_EXTRA(NSGridCell, cell)->_customPlacementConstraints;

        if (view == nil || NS_EXTRA(NSGridCell, cell)->_mergeHead != nil)
            continue;
        // Hidden rows and columns hide their content views; showing them again shows the views
        // the grid hid.
        if (hidden != NS_EXTRA(NSGridCell, cell)->_hiddenByGrid && (hidden || [view isHidden])) {
            [view setHidden: hidden];
            NS_EXTRA(NSGridCell, cell)->_hiddenByGrid = hidden;
        }
        if ([custom count] > 0) {
            if (hidden)
                [NSLayoutConstraint deactivateConstraints: custom];
            else
                [NSLayoutConstraint activateConstraints: custom];
        }
        if (hidden)
            continue;

        NSInteger index = [self _indexOfCell: cell];
        [self _placeCell: cell columns: &columns rows: &rows baselineAscent: blockAscent[index / columnCount]];
    }
}

- (void) layout {
    [self _arrangeCells];
    [super layout];
}

- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    for (NSView *view in [self subviews])
        if ([self cellForView: view] == nil)
            [view resizeWithOldSuperviewSize: oldSize];
    [self _arrangeCells];
}

// A content view whose content changed has another natural size.
- (void) _subviewIntrinsicContentSizeDidChange: (NSView *) subview {
    if ([self cellForView: subview] != nil)
        [self _gridChanged];
}

@end

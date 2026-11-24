#import <AppKit/AppKit.h>
#import "NSTableViewViewBased.h"
#import <objc/runtime.h>

@interface OrielTableCellViews : NSObject {
@public
    NSMutableDictionary *rows;
    NSMutableDictionary *nibs;
    NSMutableArray *reusableViews;
    NSUInteger generation;
}
@end

@implementation OrielTableCellViews
- (id)init {
    if ((self = [super init])) {
        rows = [NSMutableDictionary new];
        nibs = [NSMutableDictionary new];
        reusableViews = [NSMutableArray new];
    }
    return self;
}
- (void)dealloc {
    [rows release];
    [nibs release];
    [reusableViews release];
    [super dealloc];
}
@end

static char cellViewsKey, rowCellsKey, rowColumnCountKey;

static OrielTableCellViews *cellViews(NSTableView *table, BOOL create) {
    OrielTableCellViews *state = objc_getAssociatedObject(table, &cellViewsKey);
    if (state == nil && create) {
        state = [[[OrielTableCellViews alloc] init] autorelease];
        objc_setAssociatedObject(table, &cellViewsKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static void checkRow(NSTableView *table, NSInteger row) {
    if (row < 0 || row >= [table numberOfRows])
        [NSException raise:NSRangeException format:@"Table row %ld is out of range", (long)row];
}

static void recycleRow(OrielTableCellViews *state, NSView *row) {
    NSDictionary *cells = objc_getAssociatedObject(row, &rowCellsKey);
    for (NSView *view in [cells allValues]) {
        [view removeFromSuperview];
        // Bound retained cell trees independently of the number of rows visited.
        if ([view identifier] != nil && [state->reusableViews count] < 64)
            [state->reusableViews addObject:view];
    }
    [row removeFromSuperview];
}

@implementation NSTableView (OrielViewBased)

- (void)registerNib:(NSNib *)nib forIdentifier:(NSString *)identifier {
    if (identifier == nil) {
        [NSException raise:NSInvalidArgumentException format:@"A table view identifier is required"];
        return;
    }
    OrielTableCellViews *state = cellViews(self, YES);
    if (nib != nil)
        [state->nibs setObject:nib forKey:identifier];
    else
        [state->nibs removeObjectForKey:identifier];
    for (NSInteger index = [state->reusableViews count]; index-- > 0;)
        if ([[[state->reusableViews objectAtIndex:index] identifier] isEqual:identifier])
            [state->reusableViews removeObjectAtIndex:index];
}

- (NSDictionary *)registeredNibsByIdentifier {
    OrielTableCellViews *state = cellViews(self, NO);
    return state ? [[state->nibs copy] autorelease] : @{};
}

- (NSView *)makeViewWithIdentifier:(NSString *)identifier owner:(id)owner {
    if (identifier == nil) {
        [NSException raise:NSInvalidArgumentException format:@"A table view identifier is required"];
        return nil;
    }
    OrielTableCellViews *state = cellViews(self, YES);
    for (NSInteger index = [state->reusableViews count]; index-- > 0;) {
        NSView *view = [state->reusableViews objectAtIndex:index];
        if ([[view identifier] isEqual:identifier]) {
            [[view retain] autorelease];
            [state->reusableViews removeObjectAtIndex:index];
            return view;
        }
    }

    NSNib *nib = [[[state->nibs objectForKey:identifier] retain] autorelease];
    NSArray *objects = nil;
    if (![nib instantiateWithOwner:owner topLevelObjects:&objects])
        return nil;
    NSView *result = nil;
    for (id object in objects) {
        if (![object isKindOfClass:[NSView class]])
            continue;
        if (result == nil || [[object identifier] isEqual:identifier])
            result = object;
        if ([[object identifier] isEqual:identifier])
            break;
    }
    [result setIdentifier:identifier];
    return [[result retain] autorelease];
}

- (BOOL)_darlingUsesCellViews {
    return [[self delegate] respondsToSelector:@selector(tableView:viewForTableColumn:row:)];
}

- (void)_darlingInvalidateCellViews {
    OrielTableCellViews *state = cellViews(self, NO);
    if (state == nil)
        return;

    state->generation++;
    NSArray *rows = [[state->rows allValues] retain];
    [state->rows removeAllObjects];
    for (NSView *row in rows)
        recycleRow(state, row);
    [rows release];
}

- (NSTableRowView *)rowViewAtRow:(NSInteger)row makeIfNecessary:(BOOL)create {
    checkRow(self, row);
    OrielTableCellViews *state = cellViews(self, create);
    NSTableRowView *view = state ? [[[state->rows objectForKey:@(row)] retain] autorelease] : nil;
    if (view != nil && !NSIntersectsRect([self rectOfRow:row], [self visibleRect])) {
        [state->rows removeObjectForKey:@(row)];
        recycleRow(state, view);
        view = nil;
    }
    if (view != nil || !create || ![self _darlingUsesCellViews])
        return view;

    NSUInteger generation = state->generation;
    id delegate = [self delegate];
    if ([delegate respondsToSelector:@selector(tableView:rowViewForRow:)])
        view = [delegate tableView:self rowViewForRow:row];
    if (generation != state->generation)
        return nil;
    if (view == nil)
        view = [[[NSTableRowView alloc] initWithFrame:NSZeroRect] autorelease];

    NSRect frame = [self rectOfRow:row];
    objc_setAssociatedObject(view, &rowColumnCountKey, @([self numberOfColumns]),
        OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [view setFrame:frame];
    if (generation != state->generation)
        return nil;
    if (NSIntersectsRect(frame, [self visibleRect])) {
        [state->rows setObject:view forKey:@(row)];
        [self addSubview:view];
    }
    return generation == state->generation ? view : nil;
}

- (NSView *)viewAtColumn:(NSInteger)column row:(NSInteger)row makeIfNecessary:(BOOL)create {
    checkRow(self, row);
    if (column < 0 || column >= [self numberOfColumns])
        return nil;

    NSTableRowView *rowView = [[[self rowViewAtRow:row makeIfNecessary:create] retain] autorelease];
    if (rowView == nil)
        return nil;
    NSMutableDictionary *cells = objc_getAssociatedObject(rowView, &rowCellsKey);
    NSView *view = [cells objectForKey:@(column)];
    if (view != nil || !create)
        return view;

    OrielTableCellViews *state = cellViews(self, YES);
    NSUInteger generation = state->generation;
    view = [[self delegate] tableView:self viewForTableColumn:[[self tableColumns] objectAtIndex:column] row:row];
    if (view == nil || generation != state->generation)
        return nil;

    if (cells == nil) {
        cells = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(rowView, &rowCellsKey, cells, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSRect frame = [self frameOfCellAtColumn:column row:row];
    frame.origin.x -= [rowView frame].origin.x;
    frame.origin.y -= [rowView frame].origin.y;
    [view setFrame:frame];
    if (generation != state->generation)
        return nil;
    [cells setObject:view forKey:@(column)];
    [rowView addSubview:view];
    return generation == state->generation ? view : nil;
}

- (NSInteger)rowForView:(NSView *)view {
    OrielTableCellViews *state = cellViews(self, NO);
    for (NSView *ancestor = view; ancestor != nil && ancestor != self; ancestor = [ancestor superview]) {
        for (NSNumber *row in (state ? state->rows : nil))
            if ([state->rows objectForKey:row] == ancestor)
                return [row integerValue];
    }
    return -1;
}

- (NSInteger)columnForView:(NSView *)view {
    NSInteger row = [self rowForView:view];
    if (row < 0)
        return -1;
    NSView *rowView = [self rowViewAtRow:row makeIfNecessary:NO];
    NSDictionary *cells = objc_getAssociatedObject(rowView, &rowCellsKey);
    for (NSView *ancestor = view; ancestor != nil && ancestor != rowView; ancestor = [ancestor superview]) {
        for (NSNumber *column in cells)
            if ([cells objectForKey:column] == ancestor)
                return [column integerValue];
    }
    return -1;
}

- (void)_darlingLayoutCellViews {
    OrielTableCellViews *state = cellViews(self, NO);
    NSUInteger generation = state ? state->generation : 0;
    for (NSNumber *row in [(state ? state->rows : nil) allKeys]) {
        NSTableRowView *view = [[[state->rows objectForKey:row] retain] autorelease];
        NSInteger index = [row integerValue];
        NSRect frame = [self rectOfRow:index];
        if (index >= [self numberOfRows] || !NSIntersectsRect(frame, [self visibleRect])) {
            [state->rows removeObjectForKey:row];
            recycleRow(state, view);
            if (generation != state->generation)
                return;
            continue;
        }
        [view setFrame:frame];
        if (generation != state->generation)
            return;
        NSDictionary *cells = objc_getAssociatedObject(view, &rowCellsKey);
        for (NSNumber *column in [cells allKeys]) {
            NSRect cellFrame = [self frameOfCellAtColumn:[column integerValue] row:index];
            cellFrame.origin.x -= frame.origin.x;
            cellFrame.origin.y -= frame.origin.y;
            [[cells objectForKey:column] setFrame:cellFrame];
            if (generation != state->generation)
                return;
        }
    }
}
@end

@implementation NSTableRowView (OrielTableColumns)

- (NSInteger)numberOfColumns {
    return [objc_getAssociatedObject(self, &rowColumnCountKey) integerValue];
}

- (NSView *)viewAtColumn:(NSInteger)column {
    if (column < 0 || column >= [self numberOfColumns])
        return nil;
    NSDictionary *cells = objc_getAssociatedObject(self, &rowCellsKey);
    return [cells objectForKey:@(column)];
}
@end

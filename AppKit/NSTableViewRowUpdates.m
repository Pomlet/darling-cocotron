#import <AppKit/AppKit.h>
#import "NSTableViewRowUpdates.h"
#import "NSTableViewViewBased.h"

@implementation NSTableView (OrielRowUpdates)

// Apply model changes synchronously; animated row transitions are not implemented.
- (void)_darlingChangeRowCount:(NSInteger)count selection:(NSIndexSet *)selection {
    BOOL automatic = ![self _darlingIsUpdatingRows];
    if (automatic)
        [self beginUpdates];

    _numberOfRows = count;
    if (![_selectedRowIndexes isEqualToIndexSet:selection])
        [self _setSelectedRowIndexes:selection];
    [self _darlingInvalidateCellViews];

    if (automatic)
        [self endUpdates];
}

- (void)insertRowsAtIndexes:(NSIndexSet *)indexes withAnimation:(NSTableViewAnimationOptions)options {
    NSUInteger inserted = [indexes count];
    if (inserted == 0)
        return;
    NSInteger count = [self numberOfRows];
    if (inserted > NSIntegerMax - count || [indexes lastIndex] >= count + inserted) {
        [NSException raise:NSRangeException format:@"Inserted table rows are out of range"];
        return;
    }

    NSMutableIndexSet *selection = [[_selectedRowIndexes mutableCopy] autorelease];
    for (NSUInteger index = [indexes firstIndex]; index != NSNotFound; index = [indexes indexGreaterThanIndex:index])
        [selection shiftIndexesStartingAtIndex:index by:1];
    [self _darlingChangeRowCount:count + inserted selection:selection];
}

- (void)removeRowsAtIndexes:(NSIndexSet *)indexes withAnimation:(NSTableViewAnimationOptions)options {
    if ([indexes count] == 0)
        return;
    NSInteger count = [self numberOfRows];
    if ([indexes lastIndex] >= count) {
        [NSException raise:NSRangeException format:@"Removed table rows are out of range"];
        return;
    }

    NSMutableIndexSet *selection = [[_selectedRowIndexes mutableCopy] autorelease];
    for (NSUInteger index = [indexes lastIndex]; index != NSNotFound; index = [indexes indexLessThanIndex:index]) {
        [selection removeIndex:index];
        [selection shiftIndexesStartingAtIndex:index + 1 by:-1];
    }
    [self _darlingChangeRowCount:count - [indexes count] selection:selection];
}

- (void)moveRowAtIndex:(NSInteger)from toIndex:(NSInteger)to {
    NSInteger count = [self numberOfRows];
    if (from < 0 || to < 0 || from >= count || to >= count) {
        [NSException raise:NSRangeException format:@"Moved table row is out of range"];
        return;
    }
    if (from == to)
        return;

    NSMutableIndexSet *selection = [NSMutableIndexSet indexSet];
    for (NSUInteger index = [_selectedRowIndexes firstIndex]; index != NSNotFound;
         index = [_selectedRowIndexes indexGreaterThanIndex:index]) {
        NSUInteger moved = index;
        if (index == from)
            moved = to;
        else if (from < to && index > from && index <= to)
            moved--;
        else if (from > to && index >= to && index < from)
            moved++;
        [selection addIndex:moved];
    }
    [self _darlingChangeRowCount:count selection:selection];
}
@end

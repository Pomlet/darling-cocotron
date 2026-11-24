#import <AppKit/NSTableView.h>

@interface NSTableView (OrielRowUpdatesInternal)
- (BOOL)_darlingIsUpdatingRows;
- (void)_darlingRecomputeTableRows;
- (void)_setSelectedRowIndexes:(NSIndexSet *)indexes;
@end

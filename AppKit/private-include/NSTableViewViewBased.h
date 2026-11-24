#import <AppKit/NSTableView.h>

@interface NSTableView (OrielViewBasedInternal)
- (BOOL)_darlingUsesCellViews;
- (void)_darlingInvalidateCellViews;
- (void)_darlingLayoutCellViews;
@end

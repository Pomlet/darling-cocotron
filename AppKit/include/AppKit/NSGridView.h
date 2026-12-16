/*
 * Copyright (C) 2026 Darling Developers
 */
#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSView.h>

NS_ASSUME_NONNULL_BEGIN

@class NSGridRow, NSGridColumn, NSGridCell;

typedef NS_ENUM(NSInteger, NSGridCellPlacement) {
    NSGridCellPlacementInherited = 0,
    NSGridCellPlacementNone,
    NSGridCellPlacementLeading,
    NSGridCellPlacementTop = NSGridCellPlacementLeading,
    NSGridCellPlacementTrailing,
    NSGridCellPlacementBottom = NSGridCellPlacementTrailing,
    NSGridCellPlacementCenter,
    NSGridCellPlacementFill,
};

typedef NS_ENUM(NSInteger, NSGridRowAlignment) {
    NSGridRowAlignmentInherited = 0,
    NSGridRowAlignmentNone,
    NSGridRowAlignmentFirstBaseline,
    NSGridRowAlignmentLastBaseline,
};

// The size of a row or column that fits its content views.
APPKIT_EXPORT const CGFloat NSGridViewSizeForContent;

// Content views are placed by frame in -layout; the grid's intrinsic content
// size is the size its rows and columns take.
#define _NS_SIDE_NSGridView 0, 1,
// Legacy ObjC ABI (i386): instance size must stay Apple's 128 bytes.
@interface NSGridView : NSView {
    NS_LEGACY_IVAR_PAD(_NSGridViewReserved, 48)
    NS_EXTRA_IVARS_BEGIN(NSGridView)
        NSMutableArray *_rows;
        NSMutableArray *_columns;
        NSMutableArray *_cells; // row-major, numberOfRows * numberOfColumns
        NSGridCellPlacement _xPlacement;
        NSGridCellPlacement _yPlacement;
        NSGridRowAlignment _rowAlignment;
        CGFloat _rowSpacing;
        CGFloat _columnSpacing;
    NS_SIDE_IVARS_END(NSGridView)
}

+ (instancetype) gridViewWithNumberOfColumns: (NSInteger) columnCount rows: (NSInteger) rowCount;
+ (instancetype) gridViewWithViews: (NSArray<NSArray<NSView *> *> *) rows;

@property(readonly) NSInteger numberOfRows;
@property(readonly) NSInteger numberOfColumns;

- (NSGridRow *) rowAtIndex: (NSInteger) index;
- (NSInteger) indexOfRow: (NSGridRow *) row;
- (NSGridColumn *) columnAtIndex: (NSInteger) index;
- (NSInteger) indexOfColumn: (NSGridColumn *) column;
- (NSGridCell *) cellAtColumnIndex: (NSInteger) columnIndex rowIndex: (NSInteger) rowIndex;
- (nullable NSGridCell *) cellForView: (NSView *) view;

- (NSGridRow *) addRowWithViews: (NSArray<NSView *> *) views;
- (NSGridRow *) insertRowAtIndex: (NSInteger) index withViews: (NSArray<NSView *> *) views;
- (void) moveRowAtIndex: (NSInteger) fromIndex toIndex: (NSInteger) toIndex;
- (void) removeRowAtIndex: (NSInteger) index;

- (NSGridColumn *) addColumnWithViews: (NSArray<NSView *> *) views;
- (NSGridColumn *) insertColumnAtIndex: (NSInteger) index withViews: (NSArray<NSView *> *) views;
- (void) moveColumnAtIndex: (NSInteger) fromIndex toIndex: (NSInteger) toIndex;
- (void) removeColumnAtIndex: (NSInteger) index;

@property NSGridCellPlacement xPlacement;
@property NSGridCellPlacement yPlacement;
@property NSGridRowAlignment rowAlignment;
@property CGFloat rowSpacing;
@property CGFloat columnSpacing;

- (void) mergeCellsInHorizontalRange: (NSRange) hRange verticalRange: (NSRange) vRange;

@end

#define _NS_SIDE_NSGridRow 0, 1,
// Legacy ObjC ABI (i386): instance size must stay Apple's 56 bytes.
@interface NSGridRow : NSObject <NSCoding> {
    NS_LEGACY_IVAR_PAD(_NSGridRowReserved, 52)
    NS_EXTRA_IVARS_BEGIN(NSGridRow)
        NSGridView *_gridView;
        NSGridCellPlacement _yPlacement;
        NSGridRowAlignment _rowAlignment;
        CGFloat _height;
        CGFloat _topPadding;
        CGFloat _bottomPadding;
        BOOL _hidden;
    NS_SIDE_IVARS_END(NSGridRow)
}

@property(readonly, weak) NSGridView *gridView;
@property(readonly) NSInteger numberOfCells;
- (NSGridCell *) cellAtIndex: (NSInteger) index;

@property NSGridCellPlacement yPlacement;
@property NSGridRowAlignment rowAlignment;
@property CGFloat height;
@property CGFloat topPadding;
@property CGFloat bottomPadding;
@property(getter=isHidden) BOOL hidden;

- (void) mergeCellsInRange: (NSRange) range;

@end

#define _NS_SIDE_NSGridColumn 0, 1,
// Legacy ObjC ABI (i386): instance size must stay Apple's 48 bytes.
@interface NSGridColumn : NSObject <NSCoding> {
    NS_LEGACY_IVAR_PAD(_NSGridColumnReserved, 44)
    NS_EXTRA_IVARS_BEGIN(NSGridColumn)
        NSGridView *_gridView;
        NSGridCellPlacement _xPlacement;
        CGFloat _width;
        CGFloat _leadingPadding;
        CGFloat _trailingPadding;
        BOOL _hidden;
    NS_SIDE_IVARS_END(NSGridColumn)
}

@property(readonly, weak) NSGridView *gridView;
@property(readonly) NSInteger numberOfCells;
- (NSGridCell *) cellAtIndex: (NSInteger) index;

@property NSGridCellPlacement xPlacement;
@property CGFloat width;
@property CGFloat leadingPadding;
@property CGFloat trailingPadding;
@property(getter=isHidden) BOOL hidden;

- (void) mergeCellsInRange: (NSRange) range;

@end

#define _NS_SIDE_NSGridCell 0, 1,
// Legacy ObjC ABI (i386): instance size must stay Apple's 48 bytes.
@interface NSGridCell : NSObject <NSCoding> {
@public // the grid view reads its cells' state
    NS_LEGACY_IVAR_PAD(_NSGridCellReserved, 44)
    NS_EXTRA_IVARS_BEGIN(NSGridCell)
        NSGridRow *_row;
        NSGridColumn *_column;
        NSView *_contentView;
        NSGridCellPlacement _xPlacement;
        NSGridCellPlacement _yPlacement;
        NSGridRowAlignment _rowAlignment;
        NSArray *_customPlacementConstraints;
        NSGridCell *_mergeHead; // the top-leading cell of the merged area that covers this one
        NSSize _ownSize;    // the content view's size before the grid resized it
        NSSize _placedSize; // the size the grid gave the content view
        BOOL _hiddenByGrid;
    NS_SIDE_IVARS_END(NSGridCell)
}

// Stands for "no content view" in the arrays of the ...WithViews: methods.
@property(class, readonly, strong) NSView *emptyContentView;

@property(nullable, strong) __kindof NSView *contentView;
@property(readonly, weak) NSGridRow *row;
@property(readonly, weak) NSGridColumn *column;

@property NSGridCellPlacement xPlacement;
@property NSGridCellPlacement yPlacement;
@property NSGridRowAlignment rowAlignment;
@property(copy) NSArray<NSLayoutConstraint *> *customPlacementConstraints;

@end

NS_ASSUME_NONNULL_END

/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// QUIRK test for -[NSTableView rectOfRow:] in NSTableView.m: a row spans the
// whole table where the table is wider than its columns, so a view-based
// table's row view, which holds the selection highlight, reaches the table's
// right edge. The table itself still sizes to its columns and its clip view.
// Needs a display. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

@interface Source : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@end

@implementation Source
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return 3;
}
- (NSView *) tableView: (NSTableView *) table viewForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return [[[NSTableCellView alloc] initWithFrame: NSMakeRect(0, 0, 100, 17)] autorelease];
}
@end

int main(void) {
    [NSApplication sharedApplication];
    Source *source = [[Source alloc] init];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 100)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 400, 100)] autorelease];
    [scroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 400, 100)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];
    [column setWidth: 100];
    [table addTableColumn: column];
    [table setColumnAutoresizingStyle: NSTableViewNoColumnAutoresizing];
    [table setDelegate: source];
    [table setDataSource: source];
    [scroll setDocumentView: table];
    [window setContentView: scroll];
    [table reloadData];
    [window orderFront: nil];
    [window layoutIfNeeded];
    [window displayIfNeeded];

    CGFloat tableWidth = NSWidth([table bounds]);
    expect(NSWidth([table rectOfColumn: 0]) < tableWidth, "the column is narrower than the table");
    expect(NSWidth([table rectOfRow: 1]) == tableWidth, "a row is as wide as the table");
    NSTableRowView *rowView = [table rowViewAtRow: 1 makeIfNecessary: NO];
    expect(rowView != nil && NSEqualRects([rowView frame], [table rectOfRow: 1]), "the row view covers the whole row");

    [column setWidth: 600];
    [table tile];
    expect(NSWidth([table bounds]) >= 603 && NSWidth([table rectOfRow: 0]) == NSWidth([table bounds]),
           "a table wider than its clip view still has rows as wide as itself");
    [column setWidth: 100];
    [table tile];
    expect(NSWidth([table bounds]) == NSWidth([[table superview] bounds]),
           "with narrower columns again, the table shrinks back to its clip view");

    [window setContentSize: NSMakeSize(500, 100)];
    [window layoutIfNeeded];
    [window displayIfNeeded];
    rowView = [table rowViewAtRow: 1 makeIfNecessary: NO];
    expect(rowView != nil && NSWidth([rowView frame]) == NSWidth([table bounds]),
           "after the table widens, the row view follows it");

    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}

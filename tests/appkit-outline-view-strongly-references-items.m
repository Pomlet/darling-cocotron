/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSOutlineView stronglyReferencesItems] is YES by default: the outline view
 * retains the items its data source returns, so a data source may return
 * objects that nothing else keeps. With NO, the items are the data source's
 * to keep alive.
 *
 * The data source returns new autoreleased items each time it is asked. The
 * test loads the rows inside an autorelease pool, drains it and counts the
 * items that were deallocated.
 *
 * No display needed. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static int deallocated;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface Item : NSObject
@end

@implementation Item
- (void)dealloc
{
    deallocated++;
    [super dealloc];
}
@end

@interface Source : NSObject <NSOutlineViewDataSource>
@end

@implementation Source
- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
    return item == nil ? 3 : 0;
}

- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item
{
    return [[Item new] autorelease];
}

- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
    return NO;
}

- (id)outlineView:(NSOutlineView *)outlineView objectValueForTableColumn:(NSTableColumn *)column byItem:(id)item
{
    return @"";
}
@end

// Loads the rows in a pool of their own; answers how many items were deallocated when it drained.
static int loadRows(NSOutlineView *outlineView)
{
    deallocated = 0;
    @autoreleasepool {
        [outlineView reloadData];
        [outlineView numberOfRows];
    }
    return deallocated;
}

int main(void)
{
    @autoreleasepool {
        NSOutlineView *outlineView = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"c"] autorelease];
        [outlineView addTableColumn:column];
        [outlineView setOutlineTableColumn:column];
        Source *source = [[Source new] autorelease];
        [outlineView setDataSource:source];

        expect([outlineView stronglyReferencesItems], "stronglyReferencesItems is YES by default");
        expect(loadRows(outlineView) == 0, "the outline view keeps its items alive");
        expect([[outlineView itemAtRow:2] isKindOfClass:[Item class]], "a row's item is still usable");

        [outlineView setStronglyReferencesItems:NO];
        expect(![outlineView stronglyReferencesItems], "stronglyReferencesItems can be turned off");
        expect(loadRows(outlineView) == 6, "without it the items are released, the previous ones too");
        [outlineView release];
    }
    printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
    return failures != 0;
}

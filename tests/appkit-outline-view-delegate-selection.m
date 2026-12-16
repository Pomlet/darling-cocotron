// NSOutlineView asks its own delegate methods about selection the user makes:
// outlineView:selectionIndexesForProposedSelection: takes precedence over
// outlineView:shouldSelectItem:, a refused click keeps the selection, and selection made by the
// program is not subject to either
// (https://developer.apple.com/documentation/appkit/nsoutlineviewdelegate).
#import <AppKit/AppKit.h>
#include <stdlib.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition) {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

@interface Items : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
    NSArray *items;
    NSString *refused;
    BOOL offersProposal;
    NSInteger shouldCalls, proposalCalls;
}
@end

@implementation Items
- (BOOL)respondsToSelector:(SEL)selector
{
    if (!offersProposal && selector == @selector(outlineView:selectionIndexesForProposedSelection:))
        return NO;
    return [super respondsToSelector:selector];
}
- (NSInteger)outlineView:(NSOutlineView *)view numberOfChildrenOfItem:(id)item
{
    return item == nil ? [items count] : 0;
}
- (id)outlineView:(NSOutlineView *)view child:(NSInteger)index ofItem:(id)item
{
    return [items objectAtIndex:index];
}
- (BOOL)outlineView:(NSOutlineView *)view isItemExpandable:(id)item
{
    return NO;
}
- (id)outlineView:(NSOutlineView *)view objectValueForTableColumn:(NSTableColumn *)column byItem:(id)item
{
    return item;
}
- (BOOL)outlineView:(NSOutlineView *)view shouldSelectItem:(id)item
{
    shouldCalls++;
    return ![item isEqual:refused];
}
- (NSIndexSet *)outlineView:(NSOutlineView *)view selectionIndexesForProposedSelection:(NSIndexSet *)proposed
{
    proposalCalls++;
    return proposed;
}
@end

static NSWindow *window;
static NSOutlineView *outlineView;

static void click(NSInteger row)
{
    NSRect cell = [outlineView frameOfCellAtColumn:0 row:row];
    NSPoint point = [outlineView convertPoint:NSMakePoint(NSMidX(cell), NSMidY(cell)) toView:nil];
    NSEvent *up = [NSEvent mouseEventWithType:NSLeftMouseUp location:point modifierFlags:0 timestamp:0
                                 windowNumber:[window windowNumber] context:nil eventNumber:row clickCount:1 pressure:0];
    NSEvent *down = [NSEvent mouseEventWithType:NSLeftMouseDown location:point modifierFlags:0 timestamp:0
                                   windowNumber:[window windowNumber] context:nil eventNumber:row clickCount:1 pressure:1];
    [NSApp postEvent:up atStart:NO];
    [window sendEvent:down];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask:NSAnyEventMask untilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]
                                         inMode:NSDefaultRunLoopMode dequeue:YES]) != nil)
        [NSApp sendEvent:event];
}

static Items *setup(BOOL offersProposal)
{
    [window close];
    window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200) styleMask:NSBorderlessWindowMask
                                           backing:NSBackingStoreBuffered defer:NO];
    [window setReleasedWhenClosed:NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
    outlineView = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
    [column setWidth:280];
    [outlineView addTableColumn:column];
    [outlineView setOutlineTableColumn:column];
    Items *items = [[Items alloc] init];
    items->items = [@[@"alpha", @"beta", @"gamma"] retain];
    items->refused = @"beta";
    items->offersProposal = offersProposal;
    [outlineView setDataSource:items];
    [outlineView setDelegate:items];
    [scroll setDocumentView:outlineView];
    [window setContentView:scroll];
    [window makeKeyAndOrderFront:nil];
    [outlineView reloadData];
    return items;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        Items *items = setup(NO);
        [outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
        expect([outlineView selectedRow] == 1 && items->shouldCalls == 0, @"programmatic selection ignores the delegate");

        click(0);
        expect([outlineView selectedRow] == 0 && items->shouldCalls > 0, @"a click asks shouldSelectItem: and selects");
        click(1);
        expect([outlineView selectedRow] == 0, @"a click on a refused item keeps the selection");
        click(2);
        expect([outlineView selectedRow] == 2, @"a click selects an allowed item");

        items = setup(YES);
        click(1);
        expect(items->proposalCalls > 0 && items->shouldCalls == 0,
               @"the proposal method replaces shouldSelectItem:");
        expect([outlineView selectedRow] == 1, @"the proposal decides the selection");

        puts("OUTLINE VIEW DELEGATE SELECTION PASS");
    }
    return 0;
}

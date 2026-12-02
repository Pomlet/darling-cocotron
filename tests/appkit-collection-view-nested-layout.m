// CFLAGS: -framework Foundation -framework AppKit
// A data source that lays the collection view out again while it is asked for an item. Word's
// template gallery does this and then compares the items it was given, so none of them may be released while the
// collection view still shows them.
//  - test_nested_layout_keeps_items: every item made is shown or queued for reuse, and none is deallocated.
// GUESS: not observed on macOS; Word relies on the items staying alive there.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

static NSUInteger itemsMade, itemsFreed;

@interface Item : NSCollectionViewItem
@end
@implementation Item
- (instancetype) initWithNibName: (NSString *) name bundle: (NSBundle *) bundle {
    if ((self = [super initWithNibName: name bundle: bundle]) != nil)
        itemsMade++;
    return self;
}
- (void) dealloc {
    itemsFreed++;
    [super dealloc];
}
- (void) loadView {
    self.view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
}
@end

// Lays the view out again from inside the first request for an item
@interface NestingSource : NSObject <NSCollectionViewDataSource> {
@public
    NSInteger count;
    BOOL nested;
}
@end
@implementation NestingSource
- (NSInteger) collectionView: (NSCollectionView *) view numberOfItemsInSection: (NSInteger) section {
    return count;
}
- (NSCollectionViewItem *) collectionView: (NSCollectionView *) view itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path {
    NSCollectionViewItem *item = [view makeItemWithIdentifier: @"item" forIndexPath: path];
    if (!nested) {
        nested = YES;
        [view setNeedsLayout: YES];
        [view layoutSubtreeIfNeeded];
    }
    return item;
}
@end

static void test_nested_layout_keeps_items(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 300)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    NSCollectionView *view = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    NestingSource *source = [[NestingSource alloc] init];
    NSCollectionViewFlowLayout *layout = [[[NSCollectionViewFlowLayout alloc] init] autorelease];

    layout.itemSize = NSMakeSize(80, 30);
    source->count = 4;
    view.collectionViewLayout = layout;
    [view registerClass: [Item class] forItemWithIdentifier: @"item"];
    view.dataSource = source;
    scroll.documentView = view;
    [window.contentView addSubview: scroll];
    [view reloadData];
    [view layoutSubtreeIfNeeded];
    [pool release];

    expect(source->nested, "the data source laid the view out from inside a request");
    expect(itemsFreed == 0, "no item is deallocated while the view lives (%lu of %lu)", (unsigned long) itemsFreed,
           (unsigned long) itemsMade);
    expect([[view visibleItems] count] == 4, "four visible items (%lu)", (unsigned long) [[view visibleItems] count]);
    NSUInteger shown = 0;
    for (NSView *subview in [view subviews])
        if (![subview isHidden])
            shown++;
    expect(shown == 4, "four item views are shown (%lu)", (unsigned long) shown);

    [window release];
    [source release];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    test_nested_layout_keeps_items();
    [pool release];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}

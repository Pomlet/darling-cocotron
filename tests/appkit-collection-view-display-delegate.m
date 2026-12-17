// CFLAGS: -framework Foundation -framework AppKit
//
// NSCollectionView tells its delegate when an item or supplementary view comes into view and when it leaves
// (NSCollectionViewDelegate, macOS 10.11): -collectionView:willDisplayItem:forRepresentedObjectAtIndexPath: and
// -collectionView:willDisplaySupplementaryView:forElementKind:atIndexPath: with the objects the collection view then
// shows, and -collectionView:didEndDisplayingItem:forRepresentedObjectAtIndexPath: for the items a reload removes.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface Item : NSCollectionViewItem
@end

@implementation Item
- (void) loadView {
    self.view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
}
@end

@interface Header : NSView <NSCollectionViewElement>
@end

@implementation Header
@end

@interface Source : NSObject <NSCollectionViewDataSource, NSCollectionViewDelegate> {
@public
    NSInteger count;
    NSMutableDictionary *willDisplay, *didEnd, *supplementary;
}
@end

@implementation Source
- (NSInteger) numberOfSectionsInCollectionView: (NSCollectionView *) view {
    return 2;
}

- (NSInteger) collectionView: (NSCollectionView *) view numberOfItemsInSection: (NSInteger) section {
    return count;
}

- (NSCollectionViewItem *) collectionView: (NSCollectionView *) view itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path {
    return [view makeItemWithIdentifier: @"item" forIndexPath: path];
}

- (NSView *) collectionView: (NSCollectionView *) view
    viewForSupplementaryElementOfKind: (NSCollectionViewSupplementaryElementKind) kind
                          atIndexPath: (NSIndexPath *) path
{
    return [view makeSupplementaryViewOfKind: kind withIdentifier: @"bar" forIndexPath: path];
}

- (void) collectionView: (NSCollectionView *) view
                willDisplayItem: (NSCollectionViewItem *) item
    forRepresentedObjectAtIndexPath: (NSIndexPath *) path
{
    [willDisplay setObject: item forKey: path];
}

- (void) collectionView: (NSCollectionView *) view
               didEndDisplayingItem: (NSCollectionViewItem *) item
    forRepresentedObjectAtIndexPath: (NSIndexPath *) path
{
    [didEnd setObject: item forKey: path];
}

- (void) collectionView: (NSCollectionView *) view
    willDisplaySupplementaryView: (NSView *) supplementaryView
                  forElementKind: (NSCollectionViewSupplementaryElementKind) kind
                     atIndexPath: (NSIndexPath *) path
{
    [supplementary setObject: supplementaryView forKey: @[ kind, path ]];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Source *source = [[[Source alloc] init] autorelease];
        source->count = 3;
        source->willDisplay = [NSMutableDictionary dictionary];
        source->didEnd = [NSMutableDictionary dictionary];
        source->supplementary = [NSMutableDictionary dictionary];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 400)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 400)] autorelease];
        NSCollectionView *view = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 300, 400)] autorelease];
        NSCollectionViewFlowLayout *flow = [[[NSCollectionViewFlowLayout alloc] init] autorelease];
        flow.itemSize = NSMakeSize(50, 40);
        flow.headerReferenceSize = NSMakeSize(0, 30);
        view.collectionViewLayout = flow;
        [view registerClass: [Item class] forItemWithIdentifier: @"item"];
        [view registerClass: [Header class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader
             withIdentifier: @"bar"];
        view.dataSource = source;
        view.delegate = source;
        scroll.documentView = view;
        [window.contentView addSubview: scroll];
        [view reloadData];
        [view layoutSubtreeIfNeeded];

        CHECK([source->willDisplay count] == 6, "%lu items announced, expected 6", (unsigned long) [source->willDisplay count]);
        for (NSIndexPath *path in source->willDisplay)
            CHECK([source->willDisplay objectForKey: path] == [view itemAtIndexPath: path],
                  "announced item for %ld.%ld is not the one shown", (long) path.section, (long) path.item);
        CHECK([source->supplementary count] == 2, "%lu headers announced, expected 2",
              (unsigned long) [source->supplementary count]);
        for (NSArray *key in source->supplementary)
            CHECK([source->supplementary objectForKey: key] ==
                      [view supplementaryViewForElementKind: key[0] atIndexPath: key[1]],
                  "announced header is not the one shown");
        CHECK([source->didEnd count] == 0, "%lu items ended before any left", (unsigned long) [source->didEnd count]);

        NSDictionary *shown = [[source->willDisplay copy] autorelease];
        [source->willDisplay removeAllObjects];
        source->count = 0;
        [view reloadData];
        [view layoutSubtreeIfNeeded];

        CHECK([source->didEnd isEqual: shown], "%lu of the 6 items ended after the reload emptied the sections",
              (unsigned long) [source->didEnd count]);
        CHECK([source->willDisplay count] == 0, "%lu items announced in empty sections",
              (unsigned long) [source->willDisplay count]);
        [window release];
    }
    printf(failures ? "FAIL (%d)\n" : "COLLECTION VIEW DISPLAY DELEGATE PASS\n", failures);
    return failures != 0;
}

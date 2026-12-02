// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// NSCollectionView shows the section headers and footers a flow layout places, makes them from the class registered
// for their kind and identifier, and reuses them after a reload. The placement follows the sectionInset
// documentation: the insets lie between the header and the first line and between the last line and the footer.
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

static NSUInteger viewsMade, viewsReused;

@interface Header : NSView <NSCollectionViewElement>
@end
@implementation Header
- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) != nil)
        viewsMade++;
    return self;
}
- (void) prepareForReuse {
    viewsReused++;
}
@end

@interface Item : NSCollectionViewItem
@end
@implementation Item
- (void) loadView {
    self.view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
}
@end

@interface Source : NSObject <NSCollectionViewDataSource> {
@public
    NSUInteger asked;
}
@end
@implementation Source
- (NSInteger) numberOfSectionsInCollectionView: (NSCollectionView *) view {
    return 2;
}
- (NSInteger) collectionView: (NSCollectionView *) view numberOfItemsInSection: (NSInteger) section {
    return 3;
}
- (NSCollectionViewItem *) collectionView: (NSCollectionView *) view itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path {
    return [view makeItemWithIdentifier: @"item" forIndexPath: path];
}
- (NSView *) collectionView: (NSCollectionView *) view
    viewForSupplementaryElementOfKind: (NSCollectionViewSupplementaryElementKind) kind
                          atIndexPath: (NSIndexPath *) path
{
    asked++;
    return [view makeSupplementaryViewOfKind: kind withIdentifier: @"bar" forIndexPath: path];
}
@end

static BOOL sameRect(NSRect a, NSRect b) {
    return NSEqualRects(a, b);
}

static NSMutableArray *keep;

// Two sections of three 50x40 items, each with a 30 high header and a 20 high footer and insets of 10, in a
// width of 300: every section spans 110 points
static NSCollectionView *makeView(CGFloat height, Source *source)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, height)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, height)] autorelease];
    NSCollectionView *view = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 0, 300, height)] autorelease];
    NSCollectionViewFlowLayout *flow = [[[NSCollectionViewFlowLayout alloc] init] autorelease];
    flow.itemSize = NSMakeSize(50, 40);
    flow.sectionInset = NSEdgeInsetsMake(10, 10, 10, 10);
    flow.headerReferenceSize = NSMakeSize(0, 30);
    flow.footerReferenceSize = NSMakeSize(0, 20);
    view.collectionViewLayout = flow;
    [view registerClass: [Item class] forItemWithIdentifier: @"item"];
    [view registerClass: [Header class] forSupplementaryViewOfKind: NSCollectionElementKindSectionHeader
         withIdentifier: @"bar"];
    [view registerClass: [Header class] forSupplementaryViewOfKind: NSCollectionElementKindSectionFooter
         withIdentifier: @"bar"];
    view.dataSource = source;
    scroll.documentView = view;
    [window.contentView addSubview: scroll];
    [keep addObject: window];
    [window release];
    [view reloadData];
    [view layoutSubtreeIfNeeded];
    return view;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        keep = [[NSMutableArray alloc] init];
        Source *source = [[[Source alloc] init] autorelease];
        NSCollectionView *view = makeView(400, source);
        NSCollectionViewFlowLayout *flow = (NSCollectionViewFlowLayout *) view.collectionViewLayout;

        NSIndexPath *first = [NSIndexPath indexPathForItem: 0 inSection: 0];
        NSIndexPath *second = [NSIndexPath indexPathForItem: 0 inSection: 1];
        NSRect header0 = [flow layoutAttributesForSupplementaryViewOfKind: NSCollectionElementKindSectionHeader
                                                              atIndexPath: first].frame;
        NSRect footer0 = [flow layoutAttributesForSupplementaryViewOfKind: NSCollectionElementKindSectionFooter
                                                              atIndexPath: first].frame;
        NSRect header1 = [view layoutAttributesForSupplementaryElementOfKind: NSCollectionElementKindSectionHeader
                                                                 atIndexPath: second].frame;
        expect(sameRect(header0, NSMakeRect(0, 0, 300, 30)), "header spans the width above the inset: %s",
               [NSStringFromRect(header0) UTF8String]);
        expect(sameRect([flow layoutAttributesForItemAtIndexPath: first].frame, NSMakeRect(10, 40, 50, 40)),
               "first item follows header and inset");
        expect(sameRect(footer0, NSMakeRect(0, 90, 300, 20)), "footer follows the bottom inset: %s",
               [NSStringFromRect(footer0) UTF8String]);
        expect(sameRect(header1, NSMakeRect(0, 110, 300, 30)), "next header follows the footer: %s",
               [NSStringFromRect(header1) UTF8String]);
        expect(flow.collectionViewContentSize.height == 220, "content height %g", flow.collectionViewContentSize.height);

        NSView *shown = [view supplementaryViewForElementKind: NSCollectionElementKindSectionHeader atIndexPath: second];
        expect([shown isKindOfClass: [Header class]] && [shown superview] == view && sameRect([shown frame], header1),
               "header view shown at its frame");
        expect([[view visibleSupplementaryViewsOfKind: NSCollectionElementKindSectionFooter] count] == 2, "two footers");
        expect([[view indexPathsForVisibleSupplementaryElementsOfKind: NSCollectionElementKindSectionHeader]
                   isEqual: [NSSet setWithObjects: first, second, nil]], "header index paths");
        expect(viewsMade == 4 && source->asked == 4, "made %lu, asked %lu", (unsigned long) viewsMade,
               (unsigned long) source->asked);

        [view reloadData];
        [view layoutSubtreeIfNeeded];
        expect(viewsMade == 4 && viewsReused == 4 && source->asked == 8, "reload reuses: made %lu reused %lu",
               (unsigned long) viewsMade, (unsigned long) viewsReused);
        expect(![[view supplementaryViewForElementKind: NSCollectionElementKindSectionHeader atIndexPath: first] isHidden],
               "reused view is visible");

        BOOL threw = NO;
        @try {
            [view makeSupplementaryViewOfKind: NSCollectionElementKindSectionHeader withIdentifier: @"none"
                                 forIndexPath: first];
        } @catch (NSException *e) {
            threw = [[e name] isEqual: NSInternalInconsistencyException];
        }
        expect(threw, "an unregistered identifier raises");

        // Pinned, a header stays at the top of the visible rect until the end of its section pushes it up
        Source *pinnedSource = [[[Source alloc] init] autorelease];
        NSCollectionView *pinned = makeView(100, pinnedSource);
        NSCollectionViewFlowLayout *pinnedFlow = (NSCollectionViewFlowLayout *) pinned.collectionViewLayout;
        pinnedFlow.sectionHeadersPinToVisibleBounds = YES;
        expect(pinnedFlow.sectionHeadersPinToVisibleBounds && !pinnedFlow.sectionFootersPinToVisibleBounds,
               "pinning properties");
        [pinned scrollPoint: NSMakePoint(0, 50)];
        [pinned layoutSubtreeIfNeeded];
        NSRect top = [[pinned supplementaryViewForElementKind: NSCollectionElementKindSectionHeader atIndexPath: first]
            frame];
        expect(sameRect(top, NSMakeRect(0, 50, 300, 30)), "pinned header at the visible top: %s",
               [NSStringFromRect(top) UTF8String]);
        [pinned scrollPoint: NSMakePoint(0, 100)];
        [pinned layoutSubtreeIfNeeded];
        top = [[pinned supplementaryViewForElementKind: NSCollectionElementKindSectionHeader atIndexPath: first] frame];
        expect(sameRect(top, NSMakeRect(0, 80, 300, 30)), "the section end pushes the header: %s",
               [NSStringFromRect(top) UTF8String]);
        [keep release];
    }
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}

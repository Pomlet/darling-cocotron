// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK: a tab view decoded from a keyed archive (a nib) adds the archived items with
// -addTabViewItem:, so a subclass overriding it sees each of them, in order, and the archived
// selection is kept (see the QUIRK comment in -[NSTabView initWithCoder:]). tabViewItems is a copy,
// as its property is declared, so the items can be removed while enumerating it.
// Build: clang -fobjc-arc -framework AppKit appkit-tabview-archived-items-added.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface RecordingTabView : NSTabView
@property NSMutableArray *added;
@end
@implementation RecordingTabView
- (void)addTabViewItem:(NSTabViewItem *)item {
    if (!self.added)
        self.added = [NSMutableArray array];
    [self.added addObject:item.label];
    [super addTabViewItem:item];
}
@end

// Stand in for a tab view item and a tab view in the archive.
@interface ItemStandIn : NSObject <NSCoding>
@property NSString *label;
@end
@implementation ItemStandIn
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:self.label forKey:@"NSLabel"]; }
- (id)initWithCoder:(NSCoder *)coder { return [super init]; }
@end

@interface TabViewStandIn : NSObject <NSCoding>
@property NSArray *items;
@property id selected;
@end
@implementation TabViewStandIn
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeInt:0 forKey:@"NSTvFlags"];
    [coder encodeObject:self.items forKey:@"NSTabViewItems"];
    [coder encodeObject:self.selected forKey:@"NSSelectedTabViewItem"];
}
- (id)initWithCoder:(NSCoder *)coder { return [super init]; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        ItemStandIn *first = [ItemStandIn new], *second = [ItemStandIn new];
        first.label = @"first";
        second.label = @"second";
        TabViewStandIn *standIn = [TabViewStandIn new];
        standIn.items = @[ first, second ];
        standIn.selected = second;

        NSMutableData *data = [NSMutableData data];
        NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData:data];
        [archiver setClassName:@"RecordingTabView" forClass:[TabViewStandIn class]];
        [archiver setClassName:@"NSTabViewItem" forClass:[ItemStandIn class]];
        [archiver encodeObject:standIn forKey:@"root"];
        [archiver finishEncoding];
        NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingWithData:data];
        RecordingTabView *tabView = [unarchiver decodeObjectForKey:@"root"];

        CHECK([tabView isKindOfClass:[RecordingTabView class]]);
        CHECK([tabView.added isEqual:(@[ @"first", @"second" ])]);
        CHECK(tabView.numberOfTabViewItems == 2);
        CHECK([[tabView tabViewItemAtIndex:0].label isEqual:@"first"]);
        CHECK([tabView.selectedTabViewItem.label isEqual:@"second"]);
        CHECK([tabView tabViewItemAtIndex:1].tabView == tabView);

        NSArray *items = tabView.tabViewItems;
        for (NSTabViewItem *item in items)
            [tabView removeTabViewItem:item];
        CHECK(items.count == 2);
        CHECK(tabView.numberOfTabViewItems == 0);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}

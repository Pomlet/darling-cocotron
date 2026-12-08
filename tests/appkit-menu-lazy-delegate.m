/*
 * Pomlet.
 *
 * A menu delegate that populates its menu lazily, as Microsoft Word's menus
 * do, answers -numberOfItemsInMenu: and fills the items in
 * -menu:updateItem:atIndex:shouldCancel:. Before the menu is shown, a count
 * that is not negative resizes the menu (new items are blank), and the items
 * are then updated in order until the delegate answers NO. A negative count
 * leaves the menu alone and updates no item (Apple's NSMenuDelegate
 * documentation). Each menu is cancelled from -menuWillOpen:, after the
 * update, so nothing waits for input.
 *
 * Usage: appkit-menu-lazy-delegate
 * Prints PASS/FAIL lines; exit status 1 on failure. Needs a window server. No ARC.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

@interface LazyDelegate : NSObject <NSMenuDelegate> {
@public
	NSInteger count;
	NSInteger stopAfter;
	NSInteger updates;
	NSArray *titlesWhenOpened;
}
@end

@implementation LazyDelegate
- (NSInteger)numberOfItemsInMenu:(NSMenu *)menu
{
	return count;
}

- (BOOL)menu:(NSMenu *)menu updateItem:(NSMenuItem *)item atIndex:(NSInteger)index shouldCancel:(BOOL)shouldCancel
{
	updates++;
	[item setTitle: [NSString stringWithFormat: @"lazy %ld", (long)index]];
	return index + 1 < stopAfter;
}

- (void)menuWillOpen:(NSMenu *)menu
{
	[titlesWhenOpened release];
	titlesWhenOpened = [[menu valueForKeyPath: @"itemArray.title"] retain];
	[menu cancelTracking];
}
@end

static NSMenu *menuWithItems(LazyDelegate *delegate, int items)
{
	NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Lazy"] autorelease];

	for (int i = 0; i < items; i++)
		[menu addItemWithTitle: [NSString stringWithFormat: @"old %d", i] action: NULL keyEquivalent: @""];
	[menu setDelegate: delegate];
	return menu;
}

static void popUp(NSMenu *menu, NSWindow *window)
{
	[menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(20, 20) inView: [window contentView]];
}

int main(void)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	[NSApplication sharedApplication];
	NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 200, 200)
	                                               styleMask: NSWindowStyleMaskTitled
	                                                 backing: NSBackingStoreBuffered defer: NO];
	[window orderFront: nil];

	LazyDelegate *delegate = [[LazyDelegate alloc] init];
	delegate->count = 3;
	delegate->stopAfter = 3;
	NSMenu *menu = menuWithItems(delegate, 5);
	popUp(menu, window);
	expect([delegate->titlesWhenOpened isEqual: (@[ @"lazy 0", @"lazy 1", @"lazy 2" ])],
	       "a smaller count trims the menu and every item is updated before it opens");

	delegate->count = 2;
	delegate->stopAfter = 1;
	delegate->updates = 0;
	NSMenu *empty = menuWithItems(delegate, 0);
	popUp(empty, window);
	expect([delegate->titlesWhenOpened isEqual: (@[ @"lazy 0", @"" ])] && delegate->updates == 1,
	       "an empty menu grows by blank items and updating stops when the delegate answers NO");
	expect([empty numberOfItems] == 2 && [[empty itemAtIndex: 1] action] == NULL && ![[empty itemAtIndex: 1] isSeparatorItem],
	       "an added item is blank");

	delegate->count = -1;
	delegate->updates = 0;
	NSMenu *kept = menuWithItems(delegate, 2);
	popUp(kept, window);
	expect([delegate->titlesWhenOpened isEqual: (@[ @"old 0", @"old 1" ])] && delegate->updates == 0,
	       "a negative count leaves the menu and its items alone");

	[delegate->titlesWhenOpened release];
	delegate->titlesWhenOpened = nil;
	delegate->count = 0;
	NSMenu *none = menuWithItems(delegate, 2);
	BOOL shown = [none popUpMenuPositioningItem: nil atLocation: NSMakePoint(20, 20) inView: [window contentView]];
	expect(!shown && [none numberOfItems] == 0 && [delegate->titlesWhenOpened count] == 0,
	       "a count of zero empties the menu, which then does not open");

	[delegate release];
	[window release];
	[pool drain];
	return failures ? 1 : 0;
}

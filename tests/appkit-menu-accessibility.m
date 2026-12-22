// NSMenu and NSMenuItem implement the NSAccessibility protocol: applications set accessibility
// identifiers on menu items while they build their menus. A menu lists its shown items and belongs to the item
// it is the submenu of; an item has the menu item role, its title, its enabled state, and lists its
// submenu. Needs no display. Prints PASS on success.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"File"] autorelease];
        NSMenuItem *open = [menu addItemWithTitle: @"Open" action: NULL keyEquivalent: @""];
        NSMenuItem *hidden = [menu addItemWithTitle: @"Hidden" action: NULL keyEquivalent: @""];
        NSMenuItem *recent = [menu addItemWithTitle: @"Open Recent" action: NULL keyEquivalent: @""];
        NSMenu *submenu = [[[NSMenu alloc] initWithTitle: @"Open Recent"] autorelease];
        [hidden setHidden: YES];
        [open setEnabled: NO];
        [menu setSubmenu: submenu forItem: recent];

        expect([open respondsToSelector: @selector(setAccessibilityIdentifier:)], "item answers setAccessibilityIdentifier:");
        [open setAccessibilityIdentifier: @"file.open"];
        expect([[open accessibilityIdentifier] isEqualToString: @"file.open"], "item keeps its identifier");
        expect([open accessibilityIdentifier] != nil && [recent accessibilityIdentifier] == nil, "identifiers are per item");

        expect([open isAccessibilityElement], "item is an element");
        expect([[open accessibilityRole] isEqualToString: NSAccessibilityMenuItemRole], "item role");
        expect([[open accessibilityTitle] isEqualToString: @"Open"], "item title");
        expect(![open isAccessibilityEnabled] && [recent isAccessibilityEnabled], "item enabled state");
        expect([open accessibilityParent] == menu, "item parent is its menu");
        expect([[recent accessibilityChildren] isEqual: @[submenu]], "item children are its submenu");
        expect([[open accessibilityChildren] count] == 0, "item without submenu has no children");

        expect([[menu accessibilityRole] isEqualToString: NSAccessibilityMenuRole], "menu role");
        expect([[menu accessibilityChildren] isEqual: (@[open, recent])], "menu children are its shown items");
        expect([submenu accessibilityParent] == recent, "submenu parent is its item");

        [menu setAccessibilityIdentifier: @"file"];
        expect([[menu accessibilityIdentifier] isEqualToString: @"file"], "menu keeps its identifier");

        if (failures == 0)
            printf("PASS\n");
        return failures != 0;
    }
}

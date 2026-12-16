/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Covers a quirk (see -[NSMenu _menuBarItemsWithModifierFlags:]): a top-level
 * item of the main menu without a submenu has no title in the menu bar, and
 * its key equivalent still performs its action.
 *
 * The key equivalent is checked through the public API. The menu bar titles
 * are checked through the in-window menu strip, a view of this implementation;
 * where it does not exist (macOS) that part is skipped.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static int performed;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface Target : NSObject
@end

@implementation Target
- (void)shortcut:(id)sender
{
    performed++;
}
@end

static NSMenuItem *menuItem(NSString *title)
{
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:NULL keyEquivalent:@""];
    NSMenu *submenu = [[NSMenu alloc] initWithTitle:title];
    [submenu addItemWithTitle:@"Entry" action:NULL keyEquivalent:@""];
    [item setSubmenu:submenu];
    return item;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

        Target *target = [Target new];
        NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@"Main"];
        [mainMenu addItem:menuItem(@"Application")];
        [mainMenu addItem:menuItem(@"File")];
        NSMenuItem *shortcut = [[NSMenuItem alloc] initWithTitle:@"Shortcut" action:@selector(shortcut:) keyEquivalent:@"k"];
        [shortcut setTarget:target];
        [mainMenu addItem:shortcut];
        [mainMenu addItem:menuItem(@"Help")];
        [NSApp setMainMenu:mainMenu];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                   modifierFlags:NSEventModifierFlagCommand timestamp:0
                                    windowNumber:[window windowNumber] context:nil
                                      characters:@"k" charactersIgnoringModifiers:@"k"
                                       isARepeat:NO keyCode:40];
        expect([mainMenu performKeyEquivalent:key], "the key equivalent of a top-level item without a submenu is handled");
        expect(performed == 1, "its action is performed");

        Class barClass = NSClassFromString(@"NSMainMenuView");
        if (barClass != Nil) {
            id bar = [[barClass alloc] initWithFrame:NSMakeRect(0, 0, 300, 20)];
            [bar setMenu:mainMenu];
            NSArray *shown = [bar itemArray];
            expect([shown count] == 3, "the menu bar shows the three items with a submenu");
            expect(![shown containsObject:shortcut], "the menu bar leaves out the item without a submenu");
            expect([mainMenu indexOfItem:shortcut] == 2, "the item stays in the main menu");
        }
    }
    return failures != 0;
}

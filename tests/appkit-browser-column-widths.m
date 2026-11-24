// Copyright (C) 2026 Lubos Dolezel
//
// Without automatic resizing, each NSBrowser depth keeps its own width: a set width survives a
// browser resize, a named browser saves the content widths in the user defaults and a new browser
// with that name restores them, and the default width applies to columns as they are created. In
// automatic mode a set width is remembered without changing the frames. No ARC.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed line %d: %s\n", __LINE__, #condition); return 1; \
} } while (0)

@interface Folders : NSObject
@end

@implementation Folders
- (NSInteger) browser: (NSBrowser *) browser numberOfRowsInColumn: (NSInteger) column {
    return 1;
}

- (void) browser: (NSBrowser *) browser willDisplayCell: (id) cell atRow: (NSInteger) row column: (NSInteger) column {
    [cell setStringValue: @"Folder"];
    [cell setLeaf: NO];
}
@end

static BOOL near(CGFloat actual, CGFloat expected) {
    return fabs(actual - expected) < 1e-6;
}

static NSBrowser *loadedBrowser(id delegate, NSBrowserColumnResizingType type, NSString *name) {
    NSBrowser *browser = [[[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];

    [browser setMaxVisibleColumns: 2];
    [browser setDelegate: delegate];
    [browser setColumnResizingType: type];
    if (name != nil)
        [browser setColumnsAutosaveName: name];
    [browser loadColumnZero];
    [browser selectRow: 0 inColumn: 0];
    return browser;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Folders *delegate = [[[Folders alloc] init] autorelease];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSString *name = [@"org.darlinghq.tests.browser." stringByAppendingString:
                [[NSProcessInfo processInfo] globallyUniqueString]];
        NSString *key = [@"NSBrowser ColumnWidths " stringByAppendingString: name];

        NSBrowser *fresh = [[[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
        CHECK([[fresh columnsAutosaveName] isEqual: @""]);
        CHECK([fresh columnResizingType] == NSBrowserAutoColumnResizing);
        CHECK([fresh defaultColumnWidth] == -1 && [fresh minColumnWidth] == 100);

        NSMutableString *mutableName = [[name mutableCopy] autorelease];
        [fresh setColumnsAutosaveName: mutableName];
        [mutableName appendString: @"changed"];
        CHECK([[fresh columnsAutosaveName] isEqual: name]);

        [defaults setObject: @[@120, @160] forKey: key];
        NSBrowser *browser = loadedBrowser(delegate, NSBrowserNoColumnResizing, name);
        CHECK([browser lastColumn] == 1);
        CHECK(near([browser widthOfColumn: 0], [browser columnWidthForColumnContentWidth: 120]));
        CHECK(near([browser widthOfColumn: 1], [browser columnWidthForColumnContentWidth: 160]));

        [browser setWidth: 210 ofColumn: 0];
        [browser setWidth: 220 ofColumn: 1];
        CHECK(near(NSWidth([browser frameOfColumn: 0]), 210) && near(NSWidth([browser frameOfColumn: 1]), 220));
        CHECK(near(NSMinX([browser frameOfColumn: 1]), 210));

        [browser setFrameSize: NSMakeSize(800, 300)];
        CHECK(near(NSWidth([browser frameOfColumn: 0]), 210) && near(NSWidth([browser frameOfColumn: 1]), 220));

        NSArray *saved = [defaults objectForKey: key];
        CHECK([saved count] == 2);
        CHECK(near([[saved objectAtIndex: 0] doubleValue], [browser columnContentWidthForColumnWidth: 210]));
        CHECK(near([[saved objectAtIndex: 1] doubleValue], [browser columnContentWidthForColumnWidth: 220]));

        NSBrowser *restored = loadedBrowser(delegate, NSBrowserNoColumnResizing, name);
        CHECK(near(NSWidth([restored frameOfColumn: 0]), 210) && near(NSWidth([restored frameOfColumn: 1]), 220));

        [NSBrowser removeSavedColumnsWithAutosaveName: name];
        CHECK([defaults objectForKey: key] == nil);

        browser = [[[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
        [browser setMaxVisibleColumns: 2];
        [browser setDelegate: delegate];
        [browser setColumnResizingType: NSBrowserNoColumnResizing];
        [browser setDefaultColumnWidth: 180];
        [browser loadColumnZero];
        [browser selectRow: 0 inColumn: 0];
        [browser setDefaultColumnWidth: 200];
        CHECK(near([browser widthOfColumn: 0], 180) && near([browser widthOfColumn: 1], 180));

        browser = loadedBrowser(delegate, NSBrowserAutoColumnResizing, nil);
        CGFloat automaticWidth = NSWidth([browser frameOfColumn: 0]);
        [browser setWidth: 210 ofColumn: 0];
        CHECK(near([browser widthOfColumn: 0], 210) && near(NSWidth([browser frameOfColumn: 0]), automaticWidth));
        [browser setColumnResizingType: NSBrowserNoColumnResizing];
        CHECK(near(NSWidth([browser frameOfColumn: 0]), 210));
        CHECK([browser widthOfColumn: 2] == -1);
    }
    puts("PASS");
    return 0;
}

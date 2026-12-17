#import <AppKit/AppKit.h>
#include <stdlib.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

// The column and row resize cursors exist and answer every direction set. GUESS (not in the public documentation,
// not observed): one direction is that direction's arrow cursor; both, and the empty set, are the two-way arrow.
int main(void)
{
    @autoreleasepool {
    expect([NSCursor columnResizeCursorInDirections:NSHorizontalDirectionsLeft] == [NSCursor resizeLeftCursor],
           @"GUESS: column left is the left cursor");
    expect([NSCursor columnResizeCursorInDirections:NSHorizontalDirectionsRight] == [NSCursor resizeRightCursor],
           @"GUESS: column right is the right cursor");
    expect([NSCursor columnResizeCursorInDirections:NSHorizontalDirectionsAll] == [NSCursor resizeLeftRightCursor],
           @"GUESS: column both ways is the left-right cursor");
    expect([NSCursor columnResizeCursorInDirections:0] == [NSCursor resizeLeftRightCursor],
           @"GUESS: column with no direction is the left-right cursor");
    expect([NSCursor columnResizeCursor] == [NSCursor columnResizeCursorInDirections:NSHorizontalDirectionsAll],
           @"columnResizeCursor is the column cursor for both directions");

    expect([NSCursor rowResizeCursorInDirections:NSVerticalDirectionsUp] == [NSCursor resizeUpCursor],
           @"GUESS: row up is the up cursor");
    expect([NSCursor rowResizeCursorInDirections:NSVerticalDirectionsDown] == [NSCursor resizeDownCursor],
           @"GUESS: row down is the down cursor");
    expect([NSCursor rowResizeCursorInDirections:NSVerticalDirectionsAll] == [NSCursor resizeUpDownCursor],
           @"GUESS: row both ways is the up-down cursor");
    expect([NSCursor rowResizeCursorInDirections:0] == [NSCursor resizeUpDownCursor],
           @"GUESS: row with no direction is the up-down cursor");
    expect([NSCursor rowResizeCursor] == [NSCursor rowResizeCursorInDirections:NSVerticalDirectionsAll],
           @"rowResizeCursor is the row cursor for both directions");

    }
    NSLog(@"PASS");
    return 0;
}

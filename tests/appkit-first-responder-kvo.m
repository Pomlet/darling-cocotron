// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// NSWindow's firstResponder is key-value observable (Apple's NSWindow
// documentation, https://developer.apple.com/documentation/appkit/nswindow/firstresponder):
// an observer hears about makeFirstResponder: with the old and new responder,
// and a responder that refuses leaves the window as the first responder.
// NSCollectionView's firstResponder (getter isFirstResponder) is fully key-value
// observing compliant too (https://developer.apple.com/documentation/appkit/nscollectionview/isfirstresponder),
// so observers of a collection view hear when it gains and loses first responder status.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface Refusing : NSView
@end
@implementation Refusing
- (BOOL) acceptsFirstResponder {
    return YES;
}
- (BOOL) becomeFirstResponder {
    return NO;
}
@end

@interface Accepting : NSView
@end
@implementation Accepting
- (BOOL) acceptsFirstResponder {
    return YES;
}
@end

@interface Observer : NSObject {
@public
    NSMutableArray *changes; // [old, new] pairs
    int priors;
}
@end
@implementation Observer
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object change: (NSDictionary *) change
                        context: (void *) context
{
    if ([change[NSKeyValueChangeNotificationIsPriorKey] boolValue]) {
        priors++;
        return;
    }
    [changes addObject: @[change[NSKeyValueChangeOldKey], change[NSKeyValueChangeNewKey]]];
}
@end

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    Accepting *first = [[[Accepting alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    Accepting *second = [[[Accepting alloc] initWithFrame: NSMakeRect(60, 0, 50, 50)] autorelease];
    Refusing *refusing = [[[Refusing alloc] initWithFrame: NSMakeRect(120, 0, 50, 50)] autorelease];
    [window.contentView addSubview: first];
    [window.contentView addSubview: second];
    [window.contentView addSubview: refusing];
    [window makeFirstResponder: first];

    Observer *observer = [[Observer alloc] init];
    observer->changes = [NSMutableArray array];
    [window addObserver: observer forKeyPath: @"firstResponder"
                options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context: NULL];

    [window makeFirstResponder: second];
    expect([observer->changes count] == 1, "makeFirstResponder: notifies observers once");
    expect([observer->changes count] > 0 && observer->changes[0][0] == first && observer->changes[0][1] == second,
           "with the old and the new first responder");

    [observer->changes removeAllObjects];
    BOOL became = [window makeFirstResponder: refusing];
    expect(!became && window.firstResponder == window, "a refusing responder leaves the window first responder");
    expect([observer->changes count] > 0 && [[observer->changes lastObject][1] isEqual: window],
           "and observers last hear the window");

    [window removeObserver: observer forKeyPath: @"firstResponder"];

    NSCollectionView *collection = [[[NSCollectionView alloc] initWithFrame: NSMakeRect(0, 60, 100, 100)] autorelease];
    collection.selectable = YES;
    [window.contentView addSubview: collection];
    [window makeFirstResponder: first];
    [observer->changes removeAllObjects];
    [collection addObserver: observer forKeyPath: @"firstResponder"
                    options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context: NULL];

    [window makeFirstResponder: collection];
    expect(collection.isFirstResponder, "a collection view is first responder after makeFirstResponder:");
    expect([observer->changes count] == 1 && [observer->changes[0][0] isEqual: @NO]
               && [observer->changes[0][1] isEqual: @YES],
           "its firstResponder observers hear NO to YES once");

    [observer->changes removeAllObjects];
    [window makeFirstResponder: second];
    expect([observer->changes count] == 1 && [observer->changes[0][0] isEqual: @YES]
               && [observer->changes[0][1] isEqual: @NO],
           "and YES to NO once when another view becomes first responder");

    [collection removeObserver: observer forKeyPath: @"firstResponder"];

    // A text field hands first responder status on to the window's field editor while it becomes
    // first responder, and the field editor hands it back when it resigns: one change each way.
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 170, 100, 22)] autorelease];
    [window.contentView addSubview: field];
    [window makeFirstResponder: window];
    [observer->changes removeAllObjects];
    [window addObserver: observer forKeyPath: @"firstResponder"
                options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew | NSKeyValueObservingOptionPrior
                context: NULL];

    [window makeFirstResponder: field];
    id editor = window.firstResponder;
    expect([editor isKindOfClass: [NSTextView class]] && editor == [field currentEditor],
           "a text field's field editor is first responder after makeFirstResponder: on the field");
    expect(observer->priors == 1 && [observer->changes count] == 1 && observer->changes[0][0] == window
               && observer->changes[0][1] == editor,
           "observers hear the window to the field editor once");

    [observer->changes removeAllObjects];
    observer->priors = 0;
    [window makeFirstResponder: window];
    expect(observer->priors == 1 && [observer->changes count] == 1 && observer->changes[0][0] == editor
               && observer->changes[0][1] == window,
           "and the field editor to the window once when the window becomes first responder");

    [window removeObserver: observer forKeyPath: @"firstResponder"];
    [observer release];
    [window close];
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    [pool release];
    return failures != 0;
}

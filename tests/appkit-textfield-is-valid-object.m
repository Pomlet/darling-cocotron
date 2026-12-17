// CFLAGS: -framework Foundation -framework AppKit
//
// When editing leaves a text field, its delegate is asked -control:isValidObject: with the field's new value
// (NSControlTextEditingDelegate); NO keeps the field editing, YES lets it end.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(ok, ...) do { if (!(ok)) { printf("FAIL " __VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface Validator : NSObject <NSTextFieldDelegate> {
@public
    BOOL valid;
    id asked;
}
@end

@implementation Validator
- (BOOL) control: (NSControl *) control isValidObject: (id) object {
    [asked release];
    asked = [object copy];
    return valid;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 60)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 180, 24)] autorelease];
        [[window contentView] addSubview: field];
        Validator *validator = [[[Validator alloc] init] autorelease];
        [field setDelegate: validator];
        [window makeKeyAndOrderFront: nil];

        CHECK([window makeFirstResponder: field], "the field did not start editing");
        [[field currentEditor] setString: @"abc"];
        BOOL ended = [window makeFirstResponder: nil];
        CHECK([validator->asked isEqual: @"abc"], "the delegate was asked about %s",
              [[validator->asked description] UTF8String]);
        CHECK(!ended && [field currentEditor] != nil, "editing ended although the delegate refused the value");

        validator->valid = YES;
        ended = [window makeFirstResponder: nil];
        CHECK(ended && [field currentEditor] == nil, "editing went on although the delegate accepted the value");
        CHECK([[field stringValue] isEqualToString: @"abc"], "the field holds %s", [[field stringValue] UTF8String]);
        [window close];
    }
    printf(failures ? "FAIL (%d)\n" : "TEXTFIELD IS VALID OBJECT PASS\n", failures);
    return failures != 0;
}

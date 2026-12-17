#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

// Unmarks its text and then tells its input context, as text views do.
@interface Field : NSView <NSTextInputClient> {
@public
    NSRange _marked;
    int _unmarks;
}
@end

@implementation Field
- (void)unmarkText
{
    _unmarks++;
    _marked = NSMakeRange(NSNotFound, 0);
    [[self inputContext] discardMarkedText];
}
- (BOOL)hasMarkedText { return _marked.location != NSNotFound; }
- (NSRange)markedRange { return _marked; }
- (NSRange)selectedRange { return NSMakeRange(0, 0); }
- (void)setMarkedText:(id)string selectedRange:(NSRange)selected replacementRange:(NSRange)replacement
{
    _marked = NSMakeRange(0, [(NSString *)string length]);
}
- (void)insertText:(id)string replacementRange:(NSRange)replacement {}
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actual { return nil; }
- (NSArray *)validAttributesForMarkedText { return @[]; }
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual { return NSZeroRect; }
- (NSUInteger)characterIndexForPoint:(NSPoint)point { return NSNotFound; }
- (void)doCommandBySelector:(SEL)selector {}
@end

int main(void)
{
    @autoreleasepool {
        Field *field = [[[Field alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)] autorelease];
        [field setMarkedText:@"ka" selectedRange:NSMakeRange(2, 0) replacementRange:NSMakeRange(NSNotFound, 0)];

        [field unmarkText];
        expect(field->_unmarks == 1, "-discardMarkedText does not call back into -unmarkText");
        expect(![field hasMarkedText], "the client's own unmarking stands");

        [field setMarkedText:@"ka" selectedRange:NSMakeRange(2, 0) replacementRange:NSMakeRange(NSNotFound, 0)];
        [[field inputContext] discardMarkedText];
        expect(field->_unmarks == 1 && [field hasMarkedText], "-discardMarkedText leaves the client's text to the client");
    }
    printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
    return failures != 0;
}

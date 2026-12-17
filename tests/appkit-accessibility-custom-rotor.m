#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface Searcher : NSObject <NSAccessibilityCustomRotorItemSearchDelegate>
@end

@implementation Searcher
- (NSAccessibilityCustomRotorItemResult *)rotor:(NSAccessibilityCustomRotor *)rotor
                      resultForSearchParameters:(NSAccessibilityCustomRotorSearchParameters *)parameters
{
    return nil;
}
@end

int main(void)
{
    @autoreleasepool {
        expect(NSAccessibilityCustomRotorTypeAny == 1 && NSAccessibilityCustomRotorTypeMisspelledWord == 16,
               "rotor type values follow the SDK declaration order");

        Searcher *searcher = [[[Searcher alloc] init] autorelease];
        NSMutableString *label = [NSMutableString stringWithString:@"Comments"];
        NSAccessibilityCustomRotor *rotor =
            [[[NSAccessibilityCustomRotor alloc] initWithLabel:label itemSearchDelegate:searcher] autorelease];
        [label appendString:@" changed"];
        expect(rotor != nil, "initWithLabel:itemSearchDelegate: returns a rotor");
        expect([rotor type] == NSAccessibilityCustomRotorTypeCustom, "a labelled rotor is a custom rotor");
        expect([[rotor label] isEqualToString:@"Comments"], "the label is copied");
        expect([rotor itemSearchDelegate] == searcher, "the item search delegate is kept");
        expect([rotor itemLoadingDelegate] == nil, "there is no item loading delegate at first");

        NSAccessibilityCustomRotor *headings =
            [[[NSAccessibilityCustomRotor alloc] initWithRotorType:NSAccessibilityCustomRotorTypeHeading
                                                itemSearchDelegate:searcher] autorelease];
        expect([headings type] == NSAccessibilityCustomRotorTypeHeading, "initWithRotorType: keeps the type");

        NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
        [view setAccessibilityCustomRotors:@[ rotor, headings ]];
        expect([[view accessibilityCustomRotors] count] == 2, "a view keeps its custom rotors");

        NSAccessibilityCustomRotorItemResult *item =
            [[[NSAccessibilityCustomRotorItemResult alloc] initWithTargetElement:view] autorelease];
        [item setTargetRange:NSMakeRange(3, 4)];
        expect([item targetElement] == view && [item itemLoadingToken] == nil, "an element result has its element");
        expect(NSEqualRanges([item targetRange], NSMakeRange(3, 4)), "the target range is kept");

        NSAccessibilityCustomRotorItemResult *pending =
            [[[NSAccessibilityCustomRotorItemResult alloc] initWithItemLoadingToken:@"page 3" customLabel:@"Note"]
                autorelease];
        expect([[pending itemLoadingToken] isEqual:@"page 3"] && [pending targetElement] == nil,
               "a token result has its token");
        expect([[pending customLabel] isEqualToString:@"Note"], "a token result has its label");

        NSAccessibilityCustomRotorSearchParameters *parameters =
            [[[NSAccessibilityCustomRotorSearchParameters alloc] init] autorelease];
        expect([parameters searchDirection] == NSAccessibilityCustomRotorSearchDirectionPrevious &&
                   [parameters currentItem] == nil && [parameters filterString] == nil,
               "new search parameters are empty");
        [parameters setCurrentItem:item];
        [parameters setSearchDirection:NSAccessibilityCustomRotorSearchDirectionNext];
        [parameters setFilterString:@"x"];
        expect([parameters currentItem] == item && [parameters searchDirection] == NSAccessibilityCustomRotorSearchDirectionNext,
               "search parameters keep their values");
        expect([[rotor itemSearchDelegate] rotor:rotor resultForSearchParameters:parameters] == nil,
               "the delegate answers through the protocol");
    }
    printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
    return failures != 0;
}

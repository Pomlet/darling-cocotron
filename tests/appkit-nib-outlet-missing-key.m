// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK: a nib outlet connection whose source has no setter, instance variable or key for the
// outlet is skipped instead of raising, so the rest of the nib still connects (see the QUIRK
// comment in -[NSNibOutletConnector establishConnection]). A source that accepts the key through
// -setValue:forUndefinedKey: still gets it, and other exceptions still propagate.
// Build: clang -fobjc-arc -framework AppKit appkit-nib-outlet-missing-key.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Connector : NSObject
- (void)setSource:(id)source;
- (void)setDestination:(id)destination;
- (void)setLabel:(NSString *)label;
- (void)establishConnection;
@end

@interface Owner : NSObject
@property id known;
@end
@implementation Owner
@end

@interface Collector : NSObject
@property NSMutableDictionary *undefined;
@end
@implementation Collector
- (void)setValue:(id)value forUndefinedKey:(NSString *)key { self.undefined[key] = value; }
@end

@interface Refuser : NSObject
@end
@implementation Refuser
- (void)setValue:(id)value forUndefinedKey:(NSString *)key {
    [NSException raise:NSInvalidArgumentException format:@"refused %@", key];
}
@end

static void connect(id source, NSString *label, id destination) {
    Connector *connector = [NSClassFromString(@"NSNibOutletConnector") new];
    [connector setSource:source];
    [connector setDestination:destination];
    [connector setLabel:label];
    [connector establishConnection];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        id destination = [NSObject new];

        Owner *owner = [Owner new];
        BOOL raised = NO;
        @try {
            connect(owner, @"missingOutlet", destination);
            connect(owner, @"known", destination);
        } @catch (NSException *e) {
            raised = YES;
        }
        CHECK(!raised);
        CHECK(owner.known == destination);

        Collector *collector = [Collector new];
        collector.undefined = [NSMutableDictionary dictionary];
        connect(collector, @"anything", destination);
        CHECK(collector.undefined[@"anything"] == destination);

        NSString *name = nil;
        @try {
            connect([Refuser new], @"anything", destination);
        } @catch (NSException *e) {
            name = e.name;
        }
        CHECK([name isEqualToString:NSInvalidArgumentException]);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}

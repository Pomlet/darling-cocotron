/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <AppKit/NSTouchBar.h>
#import <AppKit/NSTouchBarItem.h>
#import <AppKit/NSView.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>

// i'm assuming this inherits from NSView (TODO: check this assumption)
@interface NSTouchBarView : NSView
@end

// again, i'm assuming this inherits from NSTouchBarView and this should be checked later
@interface NSTouchBarItemContainerView : NSTouchBarView
@end

// Private: the Touch Bar hardware. Apps check its availability.
@interface NSFunctionRow : NSObject
@end

@implementation NSFunctionRow

+ (BOOL) isDynamicFunctionRowAvailable
{
    return NO;
}

@end

@implementation NSTouchBar

@synthesize delegate = _delegate;
@synthesize defaultItemIdentifiers = _defaultItemIdentifiers;
NS_EXTRA_SYNTHESIZE_COPY(NSTouchBar, customizationIdentifier, _customizationIdentifier, NSString *,
                         customizationIdentifier, setCustomizationIdentifier:)
NS_EXTRA_SYNTHESIZE_COPY(NSTouchBar, customizationAllowedItemIdentifiers, _customizationAllowedItemIdentifiers,
                         NSArray *, customizationAllowedItemIdentifiers, setCustomizationAllowedItemIdentifiers:)
NS_EXTRA_SYNTHESIZE_COPY(NSTouchBar, customizationRequiredItemIdentifiers, _customizationRequiredItemIdentifiers,
                         NSArray *, customizationRequiredItemIdentifiers, setCustomizationRequiredItemIdentifiers:)
NS_EXTRA_SYNTHESIZE_COPY(NSTouchBar, principalItemIdentifier, _principalItemIdentifier, NSString *,
                         principalItemIdentifier, setPrincipalItemIdentifier:)
NS_EXTRA_SYNTHESIZE_COPY(NSTouchBar, escapeKeyReplacementItemIdentifier, _escapeKeyReplacementItemIdentifier,
                         NSString *, escapeKeyReplacementItemIdentifier, setEscapeKeyReplacementItemIdentifier:)
NS_EXTRA_SYNTHESIZE_COPY(NSTouchBar, templateItems, _templateItems, NSSet *, templateItems, setTemplateItems:)

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

- (void) dealloc {
    [_defaultItemIdentifiers release];
    [_items release];
    if (NS_EXTRA_ALLOCATED(NSTouchBar, self)) {
        [NS_EXTRA(NSTouchBar, self)->_customizationIdentifier release];
        [NS_EXTRA(NSTouchBar, self)->_customizationAllowedItemIdentifiers release];
        [NS_EXTRA(NSTouchBar, self)->_customizationRequiredItemIdentifiers release];
        [NS_EXTRA(NSTouchBar, self)->_principalItemIdentifier release];
        [NS_EXTRA(NSTouchBar, self)->_escapeKeyReplacementItemIdentifier release];
        [NS_EXTRA(NSTouchBar, self)->_templateItems release];
    }
    NS_EXTRA_FREE(NSTouchBar, self);
    [super dealloc];
}

// Interface Builder archives the default identifiers, the template items and
// the customization identifier under these keys (observed in nibs compiled
// by ibtool). The keys for the other properties are our own names in the
// same form; they were not observed in Apple's archives.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) == nil)
        return nil;

    if (![coder allowsKeyedCoding]) {
        [self release];
        [NSException raise: NSInvalidArgumentException
                    format: @"NSTouchBar only supports keyed coding"];
    }

    [self setDefaultItemIdentifiers: [coder decodeObjectForKey: @"NSTouchBarDefaultItemIdentifiers"]];
    [self setTemplateItems: [coder decodeObjectForKey: @"NSTouchBarTemplateItems"]];
    [self setCustomizationIdentifier: [coder decodeObjectForKey: @"NSTouchBarCustomizationIdentifier"]];

    [self setCustomizationAllowedItemIdentifiers:
            [coder decodeObjectForKey: @"NSTouchBarCustomizationAllowedItemIdentifiers"]];
    [self setCustomizationRequiredItemIdentifiers:
            [coder decodeObjectForKey: @"NSTouchBarCustomizationRequiredItemIdentifiers"]];
    [self setPrincipalItemIdentifier: [coder decodeObjectForKey: @"NSTouchBarPrincipalItemIdentifier"]];
    [self setEscapeKeyReplacementItemIdentifier:
            [coder decodeObjectForKey: @"NSTouchBarEscapeKeyReplacementItemIdentifier"]];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"NSTouchBar only supports keyed coding"];

    [coder encodeObject: _defaultItemIdentifiers forKey: @"NSTouchBarDefaultItemIdentifiers"];
    [coder encodeObject: [self templateItems] forKey: @"NSTouchBarTemplateItems"];
    [coder encodeObject: [self customizationIdentifier] forKey: @"NSTouchBarCustomizationIdentifier"];

    [coder encodeObject: [self customizationAllowedItemIdentifiers]
                 forKey: @"NSTouchBarCustomizationAllowedItemIdentifiers"];
    [coder encodeObject: [self customizationRequiredItemIdentifiers]
                 forKey: @"NSTouchBarCustomizationRequiredItemIdentifiers"];
    [coder encodeObject: [self principalItemIdentifier] forKey: @"NSTouchBarPrincipalItemIdentifier"];
    [coder encodeObject: [self escapeKeyReplacementItemIdentifier]
                 forKey: @"NSTouchBarEscapeKeyReplacementItemIdentifier"];
}

// Without Touch Bar hardware nothing customizes the bar, so it shows the defaults.
- (NSArray *) itemIdentifiers {
    return _defaultItemIdentifiers ? _defaultItemIdentifiers : [NSArray array];
}

// There is no Touch Bar to show it on.
- (BOOL) isVisible {
    return NO;
}

- (NSTouchBarItem *) itemForIdentifier: (NSTouchBarItemIdentifier) identifier {
    NSTouchBarItem *item = [_items objectForKey: identifier];
    if (item == nil) {
        for (NSTouchBarItem *template in [self templateItems])
            if ([[template identifier] isEqual: identifier])
                return template;
    }
    if (item == nil &&
        [_delegate respondsToSelector: @selector(touchBar:makeItemForIdentifier:)])
    {
        item = [_delegate touchBar: self makeItemForIdentifier: identifier];
        if (item != nil) {
            if (_items == nil)
                _items = [[NSMutableDictionary alloc] init];
            [_items setObject: item forKey: identifier];
        }
    }
    return item;
}

@end

@implementation NSTouchBarView

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

@implementation NSTouchBarItemContainerView

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

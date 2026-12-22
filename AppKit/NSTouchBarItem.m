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

#import <AppKit/NSTouchBarItem.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSView.h>

NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceLarge =
        @"NSTouchBarItemIdentifierFixedSpaceLarge";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceSmall =
        @"NSTouchBarItemIdentifierFixedSpaceSmall";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFlexibleSpace =
        @"NSTouchBarItemIdentifierFlexibleSpace";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierOtherItemsProxy =
        @"NSTouchBarItemIdentifierOtherItemsProxy";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierCandidateList =
        @"NSTouchBarItemIdentifierCandidateList";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierCharacterPicker =
        @"NSTouchBarItemIdentifierCharacterPicker";

@interface NSColorPickerTouchBarItem : NSTouchBarItem {
    NS_LEGACY_IVAR_PAD(_NSColorPickerTouchBarItemReserved, 64)
}
@end

@interface NSSharingServicePickerTouchBarItem : NSTouchBarItem {
    NS_LEGACY_IVAR_PAD(_NSSharingServicePickerTouchBarItemReserved, 32)
}
@end

@interface NSSliderTouchBarItem : NSTouchBarItem {
    NS_LEGACY_IVAR_PAD(_NSSliderTouchBarItemReserved, 36)
}
@end

@implementation NSTouchBarItem

@synthesize identifier = _identifier;

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super init]) != nil)
        _identifier = [identifier copy];
    return self;
}

// Keys as observed in nibs compiled by ibtool.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) == nil)
        return nil;

    if (![coder allowsKeyedCoding]) {
        [self release];
        [NSException raise: NSInvalidArgumentException
                    format: @"NSTouchBarItem only supports keyed coding"];
    }

    _identifier = [[coder decodeObjectForKey: @"NSTouchBarItemIdentifier"] copy];
    NS_EXTRA(NSTouchBarItem, self)->_visibilityPriority =
            [coder decodeFloatForKey: @"NSTouchBarItemVisibilityPriority"];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"NSTouchBarItem only supports keyed coding"];

    [coder encodeObject: _identifier forKey: @"NSTouchBarItemIdentifier"];
    [coder encodeFloat: [self visibilityPriority] forKey: @"NSTouchBarItemVisibilityPriority"];
}

- (NSTouchBarItemPriority) visibilityPriority {
    return NS_EXTRA(NSTouchBarItem, self)->_visibilityPriority;
}

- (void) setVisibilityPriority: (NSTouchBarItemPriority) priority {
    NS_EXTRA(NSTouchBarItem, self)->_visibilityPriority = priority;
}

- (NSViewController *) viewController {
    return nil;
}

- (NSString *) customizationLabel {
    return @"";
}

// There is no Touch Bar to show it on.
- (BOOL) isVisible {
    return NO;
}

- (NSView *) view {
    NSView *view;
    @synchronized(self) {
        if (NS_EXTRA(NSTouchBarItem, self)->_defaultView == nil)
            NS_EXTRA(NSTouchBarItem, self)->_defaultView = [[NSView alloc] initWithFrame: NSZeroRect];
        view = [NS_EXTRA(NSTouchBarItem, self)->_defaultView retain];
    }
    return [view autorelease];
}

- (void) setView: (NSView *) view {
    NSView *old;
    [view retain];
    @synchronized(self) {
        old = NS_EXTRA(NSTouchBarItem, self)->_defaultView;
        NS_EXTRA(NSTouchBarItem, self)->_defaultView = view;
    }
    [old release];
}

- (void) dealloc {
    [_identifier release];
    if (NS_EXTRA_ALLOCATED(NSTouchBarItem, self))
        [NS_EXTRA(NSTouchBarItem, self)->_defaultView release];
    [super dealloc];
}

@end

@implementation NSColorPickerTouchBarItem

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

@implementation NSSharingServicePickerTouchBarItem

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

@implementation NSSliderTouchBarItem

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

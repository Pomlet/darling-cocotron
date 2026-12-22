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

#import <Foundation/NSObject.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSTouchBarItem.h>

@protocol NSTouchBarDelegate;

@class NSMutableDictionary, NSSet, NSString;

@interface NSTouchBar : NSObject <NSCoding> {
    id<NSTouchBarDelegate> _delegate;
    NSArray *_defaultItemIdentifiers;
    NSMutableDictionary *_items;
    NS_LEGACY_IVAR_PAD(_NSTouchBarReserved, 32)
    NS_EXTRA_IVARS_BEGIN(NSTouchBar)
        NSString *_customizationIdentifier;
        NSArray *_customizationAllowedItemIdentifiers;
        NSArray *_customizationRequiredItemIdentifiers;
        NSString *_principalItemIdentifier;
        NSString *_escapeKeyReplacementItemIdentifier;
        NSSet *_templateItems;
    NS_EXTRA_IVARS_END(NSTouchBar)
}

- (instancetype) initWithCoder: (NSCoder *) coder;

@property(assign) id<NSTouchBarDelegate> delegate;
@property(copy) NSArray *defaultItemIdentifiers;
@property(readonly, copy) NSArray *itemIdentifiers;
@property(copy) NSString *customizationIdentifier;
@property(copy) NSArray *customizationAllowedItemIdentifiers;
@property(copy) NSArray *customizationRequiredItemIdentifiers;
@property(copy) NSString *principalItemIdentifier;
@property(copy) NSString *escapeKeyReplacementItemIdentifier;
@property(copy) NSSet *templateItems;
@property(readonly, getter=isVisible) BOOL visible;

- (NSTouchBarItem *) itemForIdentifier: (NSTouchBarItemIdentifier) identifier;

@end

@protocol NSTouchBarDelegate <NSObject>
@optional
- (NSTouchBarItem *) touchBar: (NSTouchBar *) touchBar
        makeItemForIdentifier: (NSTouchBarItemIdentifier) identifier;
@end

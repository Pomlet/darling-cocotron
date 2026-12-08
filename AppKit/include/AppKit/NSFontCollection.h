/*
 This file is part of Darling.

 Copyright (C) 2024 Darling developers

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

#import <AppKit/AppKitExport.h>
#import <Foundation/Foundation.h>

typedef NS_OPTIONS(NSUInteger, NSFontCollectionVisibility) {
    NSFontCollectionVisibilityProcess = (1UL << 0),
    NSFontCollectionVisibilityUser = (1UL << 1),
    NSFontCollectionVisibilityComputer = (1UL << 2),
};

typedef NSString *NSFontCollectionName NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *NSFontCollectionMatchingOptionKey NS_TYPED_ENUM;
typedef NSString *NSFontCollectionUserInfoKey NS_TYPED_ENUM;
typedef NSString *NSFontCollectionActionTypeKey NS_TYPED_ENUM;

@class NSFontDescriptor;

@interface NSFontCollection: NSObject <NSCoding, NSCopying, NSMutableCopying> {
    id _collection;
}

+ (NSFontCollection *) fontCollectionWithDescriptors: (NSArray<NSFontDescriptor *> *) queryDescriptors;
+ (NSFontCollection *) fontCollectionWithAllAvailableDescriptors;
+ (NSFontCollection *) fontCollectionWithLocale: (NSLocale *) locale;

+ (BOOL) showFontCollection: (NSFontCollection *) collection
                   withName: (NSFontCollectionName) name
                 visibility: (NSFontCollectionVisibility) visibility
                      error: (NSError **) error;
+ (BOOL) hideFontCollectionWithName: (NSFontCollectionName) name
                         visibility: (NSFontCollectionVisibility) visibility
                              error: (NSError **) error;
+ (BOOL) renameFontCollectionWithName: (NSFontCollectionName) name
                           visibility: (NSFontCollectionVisibility) visibility
                               toName: (NSFontCollectionName) newName
                                error: (NSError **) error;

@property (class, readonly, copy) NSArray<NSFontCollectionName> *allFontCollectionNames;
+ (NSFontCollection *) fontCollectionWithName: (NSFontCollectionName) name;
+ (NSFontCollection *) fontCollectionWithName: (NSFontCollectionName) name
                                   visibility: (NSFontCollectionVisibility) visibility;

@property (readonly, copy) NSArray<NSFontDescriptor *> *queryDescriptors;
@property (readonly, copy) NSArray<NSFontDescriptor *> *exclusionDescriptors;
@property (readonly, copy) NSArray<NSFontDescriptor *> *matchingDescriptors;
- (NSArray<NSFontDescriptor *> *) matchingDescriptorsWithOptions:
        (NSDictionary<NSFontCollectionMatchingOptionKey, NSNumber *> *) options;
- (NSArray<NSFontDescriptor *> *) matchingDescriptorsForFamily: (NSString *) family;
- (NSArray<NSFontDescriptor *> *) matchingDescriptorsForFamily: (NSString *) family
                                                       options: (NSDictionary<NSFontCollectionMatchingOptionKey, NSNumber *> *) options;

@end

@interface NSMutableFontCollection: NSFontCollection

@property (copy) NSArray<NSFontDescriptor *> *queryDescriptors;
@property (copy) NSArray<NSFontDescriptor *> *exclusionDescriptors;
- (void) addQueryForDescriptors: (NSArray<NSFontDescriptor *> *) descriptors;
- (void) removeQueryForDescriptors: (NSArray<NSFontDescriptor *> *) descriptors;

@end

APPKIT_EXPORT NSNotificationName const NSFontCollectionDidChangeNotification;

APPKIT_EXPORT NSFontCollectionUserInfoKey const NSFontCollectionActionKey;
APPKIT_EXPORT NSFontCollectionUserInfoKey const NSFontCollectionNameKey;
APPKIT_EXPORT NSFontCollectionUserInfoKey const NSFontCollectionOldNameKey;
APPKIT_EXPORT NSFontCollectionUserInfoKey const NSFontCollectionVisibilityKey;

APPKIT_EXPORT NSFontCollectionActionTypeKey const NSFontCollectionWasShown;
APPKIT_EXPORT NSFontCollectionActionTypeKey const NSFontCollectionWasHidden;
APPKIT_EXPORT NSFontCollectionActionTypeKey const NSFontCollectionWasRenamed;

APPKIT_EXPORT NSFontCollectionName const NSFontCollectionAllFonts;
APPKIT_EXPORT NSFontCollectionName const NSFontCollectionUser;
APPKIT_EXPORT NSFontCollectionName const NSFontCollectionFavorites;
APPKIT_EXPORT NSFontCollectionName const NSFontCollectionRecentlyUsed;

APPKIT_EXPORT NSFontCollectionMatchingOptionKey const NSFontCollectionIncludeDisabledFontsOption;
APPKIT_EXPORT NSFontCollectionMatchingOptionKey const NSFontCollectionRemoveDuplicatesOption;
APPKIT_EXPORT NSFontCollectionMatchingOptionKey const NSFontCollectionDisallowAutoActivationOption;

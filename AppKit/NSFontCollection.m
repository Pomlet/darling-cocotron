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

#import <AppKit/NSFontCollection.h>
#import <AppKit/NSFontDescriptor.h>
#import <CoreText/CTFontCollection.h>
#import <CoreText/CTFontDescriptor.h>

NSNotificationName const NSFontCollectionDidChangeNotification = @"NSFontCollectionDidChange";

NSFontCollectionUserInfoKey const NSFontCollectionActionKey = @"NSFontCollectionAction";
NSFontCollectionUserInfoKey const NSFontCollectionNameKey = @"NSFontCollectionName";
NSFontCollectionUserInfoKey const NSFontCollectionOldNameKey = @"NSFontCollectionOldName";
NSFontCollectionUserInfoKey const NSFontCollectionVisibilityKey = @"NSFontCollectionVisibility";

NSFontCollectionActionTypeKey const NSFontCollectionWasShown = @"NSFontCollectionWasShown";
NSFontCollectionActionTypeKey const NSFontCollectionWasHidden = @"NSFontCollectionWasHidden";
NSFontCollectionActionTypeKey const NSFontCollectionWasRenamed = @"NSFontCollectionWasRenamed";

NSFontCollectionName const NSFontCollectionAllFonts = @"com.apple.AllFonts";
NSFontCollectionName const NSFontCollectionUser = @"com.apple.UserFonts";
NSFontCollectionName const NSFontCollectionFavorites = @"com.apple.Favorites";
NSFontCollectionName const NSFontCollectionRecentlyUsed = @"com.apple.RecentlyUsed";

// The matching options are CoreText's collection options.
NSFontCollectionMatchingOptionKey const NSFontCollectionIncludeDisabledFontsOption =
        @"NSFontCollectionIncludeDisabledFontsOption";
NSFontCollectionMatchingOptionKey const NSFontCollectionRemoveDuplicatesOption =
        @"kCTFontCollectionRemoveDuplicatesOption";
NSFontCollectionMatchingOptionKey const NSFontCollectionDisallowAutoActivationOption =
        @"NSFontCollectionDisallowAutoActivationOption";

static const NSFontCollectionVisibility allVisibilities[] = {
    NSFontCollectionVisibilityProcess,
    NSFontCollectionVisibilityUser,
    NSFontCollectionVisibilityComputer,
};

// Shown collections, by visibility, then name. Collections of every
// visibility are kept for the life of the process.
static NSMutableDictionary *shownCollections(NSFontCollectionVisibility visibility) {
    static NSMutableDictionary *byVisibility;
    @synchronized ([NSFontCollection class]) {
        if (byVisibility == nil)
            byVisibility = [NSMutableDictionary new];
        NSNumber *key = [NSNumber numberWithUnsignedInteger: visibility];
        NSMutableDictionary *named = [byVisibility objectForKey: key];
        if (named == nil) {
            named = [NSMutableDictionary dictionary];
            [byVisibility setObject: named forKey: key];
        }
        return named;
    }
}

static BOOL isSingleVisibility(NSFontCollectionVisibility visibility) {
    return visibility == NSFontCollectionVisibilityProcess ||
           visibility == NSFontCollectionVisibilityUser ||
           visibility == NSFontCollectionVisibilityComputer;
}

static NSArray *builtInNames(void) {
    return [NSArray arrayWithObjects: NSFontCollectionAllFonts, NSFontCollectionUser,
                                      NSFontCollectionFavorites, NSFontCollectionRecentlyUsed, nil];
}

static BOOL failWithCode(NSError **error, NSInteger code, NSString *name) {
    if (error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain
                                     code: code
                                 userInfo: [NSDictionary dictionaryWithObject: name
                                                                       forKey: NSFontCollectionNameKey]];
    return NO;
}

static void postChange(NSString *action, NSString *name, NSString *oldName,
                       NSFontCollectionVisibility visibility)
{
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    [info setObject: action forKey: NSFontCollectionActionKey];
    [info setObject: name forKey: NSFontCollectionNameKey];
    if (oldName != nil)
        [info setObject: oldName forKey: NSFontCollectionOldNameKey];
    [info setObject: [NSNumber numberWithUnsignedInteger: visibility]
             forKey: NSFontCollectionVisibilityKey];
    [[NSNotificationCenter defaultCenter] postNotificationName: NSFontCollectionDidChangeNotification
                                                        object: nil
                                                      userInfo: info];
}

// CoreText answers its own descriptors; callers of this class get
// NSFontDescriptors.
static NSArray *appKitDescriptors(CFArrayRef descriptors) {
    if (descriptors == NULL)
        return nil;
    NSMutableArray *result = [NSMutableArray array];
    for (id descriptor in (NSArray *) descriptors) {
        if ([descriptor isKindOfClass: [NSFontDescriptor class]]) {
            [result addObject: descriptor];
            continue;
        }
        NSDictionary *attributes = [(NSDictionary *) CTFontDescriptorCopyAttributes(
                (CTFontDescriptorRef) descriptor) autorelease];
        [result addObject: [NSFontDescriptor fontDescriptorWithFontAttributes: attributes]];
    }
    CFRelease(descriptors);
    return result;
}

@implementation NSFontCollection

- (instancetype) _initWithCoreTextCollection: (CTFontCollectionRef) collection {
    self = [super init];
    if (self == nil) {
        CFRelease(collection);
        return nil;
    }
    _collection = (id) CTFontCollectionCreateMutableCopy(collection);
    CFRelease(collection);
    return self;
}

- (instancetype) init {
    return [self _initWithCoreTextCollection:
            CTFontCollectionCreateWithFontDescriptors(NULL, NULL)];
}

- (void) dealloc {
    [_collection release];
    [super dealloc];
}

+ (NSFontCollection *) fontCollectionWithDescriptors: (NSArray<NSFontDescriptor *> *) queryDescriptors {
    return [[[self alloc] _initWithCoreTextCollection: CTFontCollectionCreateWithFontDescriptors(
            (CFArrayRef) queryDescriptors, NULL)] autorelease];
}

+ (NSFontCollection *) fontCollectionWithAllAvailableDescriptors {
    return [[[self alloc] _initWithCoreTextCollection:
            CTFontCollectionCreateFromAvailableFonts(NULL)] autorelease];
}

+ (NSFontCollection *) fontCollectionWithLocale: (NSLocale *) locale {
    NSString *language = [locale objectForKey: NSLocaleLanguageCode];
    if (language == nil)
        return nil;
    NSDictionary *attributes = [NSDictionary
            dictionaryWithObject: [NSArray arrayWithObject: language]
                          forKey: (NSString *) kCTFontLanguagesAttribute];
    NSFontDescriptor *query = [NSFontDescriptor fontDescriptorWithFontAttributes: attributes];
    return [self fontCollectionWithDescriptors: [NSArray arrayWithObject: query]];
}

+ (NSFontCollection *) _builtInCollectionWithName: (NSString *) name {
    if ([name isEqualToString: NSFontCollectionAllFonts])
        return [self fontCollectionWithAllAvailableDescriptors];
    if ([builtInNames() containsObject: name])
        return [self fontCollectionWithDescriptors: [NSArray array]];
    return nil;
}

+ (BOOL) showFontCollection: (NSFontCollection *) collection
                   withName: (NSFontCollectionName) name
                 visibility: (NSFontCollectionVisibility) visibility
                      error: (NSError **) error
{
    if (collection == nil || name == nil || !isSingleVisibility(visibility) ||
        [builtInNames() containsObject: name])
        return failWithCode(error, NSFileWriteNoPermissionError, name ?: @"");

    NSFontCollection *shown = [[[NSFontCollection alloc]
            _initWithCoreTextCollection: CTFontCollectionCreateMutableCopy(
                    (CTFontCollectionRef) collection->_collection)] autorelease];
    @synchronized ([NSFontCollection class]) {
        [shownCollections(visibility) setObject: shown forKey: name];
    }
    postChange(NSFontCollectionWasShown, name, nil, visibility);
    return YES;
}

+ (BOOL) hideFontCollectionWithName: (NSFontCollectionName) name
                         visibility: (NSFontCollectionVisibility) visibility
                              error: (NSError **) error
{
    BOOL found = NO;
    @synchronized ([NSFontCollection class]) {
        NSMutableDictionary *named = shownCollections(visibility);
        found = name != nil && [named objectForKey: name] != nil;
        if (found)
            [named removeObjectForKey: name];
    }
    if (!found)
        return failWithCode(error, NSFileNoSuchFileError, name ?: @"");
    postChange(NSFontCollectionWasHidden, name, nil, visibility);
    return YES;
}

+ (BOOL) renameFontCollectionWithName: (NSFontCollectionName) name
                           visibility: (NSFontCollectionVisibility) visibility
                               toName: (NSFontCollectionName) newName
                                error: (NSError **) error
{
    if (newName == nil || [builtInNames() containsObject: newName])
        return failWithCode(error, NSFileWriteNoPermissionError, newName ?: @"");

    BOOL found = NO;
    @synchronized ([NSFontCollection class]) {
        NSMutableDictionary *named = shownCollections(visibility);
        id collection = name != nil ? [[named objectForKey: name] retain] : nil;
        found = collection != nil;
        if (found) {
            [named removeObjectForKey: name];
            [named setObject: collection forKey: newName];
            [collection release];
        }
    }
    if (!found)
        return failWithCode(error, NSFileNoSuchFileError, name ?: @"");
    postChange(NSFontCollectionWasRenamed, newName, name, visibility);
    return YES;
}

+ (NSArray<NSFontCollectionName> *) allFontCollectionNames {
    NSMutableArray *names = [NSMutableArray arrayWithArray: builtInNames()];
    @synchronized ([NSFontCollection class]) {
        for (size_t i = 0; i < sizeof allVisibilities / sizeof *allVisibilities; i++) {
            for (NSString *name in shownCollections(allVisibilities[i]))
                if (![names containsObject: name])
                    [names addObject: name];
        }
    }
    return names;
}

+ (NSFontCollection *) fontCollectionWithName: (NSFontCollectionName) name {
    for (size_t i = 0; i < sizeof allVisibilities / sizeof *allVisibilities; i++) {
        NSFontCollection *collection = [self fontCollectionWithName: name
                                                         visibility: allVisibilities[i]];
        if (collection != nil)
            return collection;
    }
    return [self _builtInCollectionWithName: name];
}

+ (NSFontCollection *) fontCollectionWithName: (NSFontCollectionName) name
                                   visibility: (NSFontCollectionVisibility) visibility
{
    NSFontCollection *shown;
    @synchronized ([NSFontCollection class]) {
        shown = name != nil ? [[shownCollections(visibility) objectForKey: name] retain] : nil;
    }
    if (shown == nil)
        return nil;
    NSFontCollection *result = [[[self alloc] _initWithCoreTextCollection:
            CTFontCollectionCreateMutableCopy((CTFontCollectionRef) shown->_collection)] autorelease];
    [shown release];
    return result;
}

- (NSArray<NSFontDescriptor *> *) queryDescriptors {
    CFArrayRef queries = CTFontCollectionCopyQueryDescriptors((CTFontCollectionRef) _collection);
    return queries != NULL ? [(NSArray *) queries autorelease] : nil;
}

- (NSArray<NSFontDescriptor *> *) exclusionDescriptors {
    CFArrayRef exclusions = CTFontCollectionCopyExclusionDescriptors((CTFontCollectionRef) _collection);
    return exclusions != NULL ? [(NSArray *) exclusions autorelease] : nil;
}

- (NSArray<NSFontDescriptor *> *) matchingDescriptors {
    return [self matchingDescriptorsWithOptions: nil];
}

// Matching with options matches a copy of the collection made with them.
- (CTFontCollectionRef) _copyCollectionWithOptions: (NSDictionary *) options {
    if (options == nil)
        return (CTFontCollectionRef) CFRetain((CFTypeRef) _collection);
    NSArray *queries = [self queryDescriptors];
    CTFontCollectionRef base = queries != nil
            ? CTFontCollectionCreateWithFontDescriptors((CFArrayRef) queries, (CFDictionaryRef) options)
            : CTFontCollectionCreateFromAvailableFonts((CFDictionaryRef) options);
    CTMutableFontCollectionRef copy = CTFontCollectionCreateMutableCopy(base);
    CFRelease(base);
    CTFontCollectionSetExclusionDescriptors(copy, (CFArrayRef) [self exclusionDescriptors]);
    return copy;
}

- (NSArray<NSFontDescriptor *> *) matchingDescriptorsWithOptions:
        (NSDictionary<NSFontCollectionMatchingOptionKey, NSNumber *> *) options
{
    CTFontCollectionRef collection = [self _copyCollectionWithOptions: options];
    NSArray *result = appKitDescriptors(CTFontCollectionCreateMatchingFontDescriptors(collection));
    CFRelease(collection);
    return result;
}

- (NSArray<NSFontDescriptor *> *) matchingDescriptorsForFamily: (NSString *) family {
    return [self matchingDescriptorsForFamily: family options: nil];
}

- (NSArray<NSFontDescriptor *> *) matchingDescriptorsForFamily: (NSString *) family
                                                       options: (NSDictionary<NSFontCollectionMatchingOptionKey, NSNumber *> *) options
{
    CTFontCollectionRef collection = [self _copyCollectionWithOptions: options];
    NSArray *result = appKitDescriptors(CTFontCollectionCreateMatchingFontDescriptorsForFamily(
            collection, (CFStringRef) family, (CFDictionaryRef) options));
    CFRelease(collection);
    return result;
}

- (id) copyWithZone: (NSZone *) zone {
    if ([self class] == [NSFontCollection class])
        return [self retain];
    return [[NSFontCollection alloc] _initWithCoreTextCollection:
            CTFontCollectionCreateMutableCopy((CTFontCollectionRef) _collection)];
}

- (id) mutableCopyWithZone: (NSZone *) zone {
    return [[NSMutableFontCollection alloc] _initWithCoreTextCollection:
            CTFontCollectionCreateMutableCopy((CTFontCollectionRef) _collection)];
}

// Descriptors are archived as their attributes.
static NSArray *attributesOf(NSArray *descriptors) {
    if (descriptors == nil)
        return nil;
    NSMutableArray *result = [NSMutableArray array];
    for (NSFontDescriptor *descriptor in descriptors)
        [result addObject: [descriptor fontAttributes]];
    return result;
}

static NSArray *descriptorsWith(NSArray *attributes) {
    if (attributes == nil)
        return nil;
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *each in attributes)
        [result addObject: [NSFontDescriptor fontDescriptorWithFontAttributes: each]];
    return result;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: attributesOf([self queryDescriptors]) forKey: @"NSFontCollectionQueries"];
    [coder encodeObject: attributesOf([self exclusionDescriptors]) forKey: @"NSFontCollectionExclusions"];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    NSArray *queries = descriptorsWith([coder decodeObjectForKey: @"NSFontCollectionQueries"]);
    NSArray *exclusions = descriptorsWith([coder decodeObjectForKey: @"NSFontCollectionExclusions"]);
    self = [self _initWithCoreTextCollection: queries != nil
            ? CTFontCollectionCreateWithFontDescriptors((CFArrayRef) queries, NULL)
            : CTFontCollectionCreateFromAvailableFonts(NULL)];
    if (self != nil)
        CTFontCollectionSetExclusionDescriptors((CTMutableFontCollectionRef) _collection,
                                                (CFArrayRef) exclusions);
    return self;
}

@end

@implementation NSMutableFontCollection

@dynamic queryDescriptors, exclusionDescriptors;

- (void) setQueryDescriptors: (NSArray<NSFontDescriptor *> *) descriptors {
    CTFontCollectionSetQueryDescriptors((CTMutableFontCollectionRef) _collection,
                                        (CFArrayRef) descriptors);
}

- (void) setExclusionDescriptors: (NSArray<NSFontDescriptor *> *) descriptors {
    CTFontCollectionSetExclusionDescriptors((CTMutableFontCollectionRef) _collection,
                                            (CFArrayRef) descriptors);
}

- (void) addQueryForDescriptors: (NSArray<NSFontDescriptor *> *) descriptors {
    NSMutableArray *queries = [NSMutableArray arrayWithArray: [self queryDescriptors]];
    [queries addObjectsFromArray: descriptors];
    [self setQueryDescriptors: queries];
}

// A query is removed when its attributes equal those of a given descriptor.
- (void) removeQueryForDescriptors: (NSArray<NSFontDescriptor *> *) descriptors {
    NSArray *removed = attributesOf(descriptors);
    NSMutableArray *queries = [NSMutableArray array];
    for (NSFontDescriptor *query in [self queryDescriptors])
        if (![removed containsObject: [query fontAttributes]])
            [queries addObject: query];
    [self setQueryDescriptors: queries];
}

@end

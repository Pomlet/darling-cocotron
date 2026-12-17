/* Copyright (c) 2026 Darling Developers

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/AppKitExport.h>
#import <AppKit/NSAccessibilityProtocols.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSRange.h>

@class NSString;
@class NSAccessibilityCustomRotor;
@class NSAccessibilityCustomRotorItemResult;
@class NSAccessibilityCustomRotorSearchParameters;

typedef NS_ENUM(NSInteger, NSAccessibilityCustomRotorSearchDirection) {
    NSAccessibilityCustomRotorSearchDirectionPrevious,
    NSAccessibilityCustomRotorSearchDirectionNext,
};

typedef NS_ENUM(NSInteger, NSAccessibilityCustomRotorType) {
    NSAccessibilityCustomRotorTypeCustom = 0,
    NSAccessibilityCustomRotorTypeAny = 1,
    NSAccessibilityCustomRotorTypeAnnotation,
    NSAccessibilityCustomRotorTypeBoldText,
    NSAccessibilityCustomRotorTypeHeading,
    NSAccessibilityCustomRotorTypeHeadingLevel1,
    NSAccessibilityCustomRotorTypeHeadingLevel2,
    NSAccessibilityCustomRotorTypeHeadingLevel3,
    NSAccessibilityCustomRotorTypeHeadingLevel4,
    NSAccessibilityCustomRotorTypeHeadingLevel5,
    NSAccessibilityCustomRotorTypeHeadingLevel6,
    NSAccessibilityCustomRotorTypeImage,
    NSAccessibilityCustomRotorTypeItalicText,
    NSAccessibilityCustomRotorTypeLandmark,
    NSAccessibilityCustomRotorTypeLink,
    NSAccessibilityCustomRotorTypeList,
    NSAccessibilityCustomRotorTypeMisspelledWord,
    NSAccessibilityCustomRotorTypeTable,
    NSAccessibilityCustomRotorTypeTextField,
    NSAccessibilityCustomRotorTypeUnderlinedText,
    NSAccessibilityCustomRotorTypeVisitedLink,
    NSAccessibilityCustomRotorTypeAudiograph,
};

// Answers an assistive client stepping through the items a rotor represents.
@protocol NSAccessibilityCustomRotorItemSearchDelegate <NSObject>
- (NSAccessibilityCustomRotorItemResult *) rotor: (NSAccessibilityCustomRotor *) rotor
                       resultForSearchParameters: (NSAccessibilityCustomRotorSearchParameters *) searchParameters;
@end

// A named list of items an assistive client can step through. AppKit only holds the rotor;
// an assistive client is what searches it, through the item search delegate.
APPKIT_EXPORT
@interface NSAccessibilityCustomRotor : NSObject {
    NSAccessibilityCustomRotorType _type;
    NSString *_label;
    id<NSAccessibilityCustomRotorItemSearchDelegate> _itemSearchDelegate;
    id<NSAccessibilityElementLoading> _itemLoadingDelegate;
}

- (instancetype) initWithLabel: (NSString *) label
            itemSearchDelegate: (id<NSAccessibilityCustomRotorItemSearchDelegate>) itemSearchDelegate;
- (instancetype) initWithRotorType: (NSAccessibilityCustomRotorType) rotorType
                itemSearchDelegate: (id<NSAccessibilityCustomRotorItemSearchDelegate>) itemSearchDelegate;

@property NSAccessibilityCustomRotorType type;
@property(copy) NSString *label;
// Not retained, like weak references.
@property(assign) id<NSAccessibilityCustomRotorItemSearchDelegate> itemSearchDelegate;
@property(assign) id<NSAccessibilityElementLoading> itemLoadingDelegate;

@end

// Where a rotor search starts, in which direction, and what the items must match.
APPKIT_EXPORT
@interface NSAccessibilityCustomRotorSearchParameters : NSObject {
    NSAccessibilityCustomRotorItemResult *_currentItem;
    NSAccessibilityCustomRotorSearchDirection _searchDirection;
    NSString *_filterString;
}

@property(retain) NSAccessibilityCustomRotorItemResult *currentItem;
@property NSAccessibilityCustomRotorSearchDirection searchDirection;
@property(copy) NSString *filterString;

@end

// One item a rotor search found: an element, or a token for an element not loaded yet.
APPKIT_EXPORT
@interface NSAccessibilityCustomRotorItemResult : NSObject {
    id<NSAccessibilityElement> _targetElement;
    NSAccessibilityLoadingToken _itemLoadingToken;
    NSRange _targetRange;
    NSString *_customLabel;
}

- (instancetype) init NS_UNAVAILABLE;
+ (instancetype) new NS_UNAVAILABLE;
- (instancetype) initWithTargetElement: (id<NSAccessibilityElement>) targetElement;
- (instancetype) initWithItemLoadingToken: (NSAccessibilityLoadingToken) itemLoadingToken
                              customLabel: (NSString *) customLabel;

// Not retained, like a weak reference.
@property(readonly, assign) id<NSAccessibilityElement> targetElement;
@property(readonly, retain) NSAccessibilityLoadingToken itemLoadingToken;
@property NSRange targetRange;
@property(copy) NSString *customLabel;

@end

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

#import <AppKit/NSAccessibilityCustomRotor.h>
#import <Foundation/NSString.h>

@implementation NSAccessibilityCustomRotor

@synthesize type = _type;
@synthesize label = _label;
@synthesize itemSearchDelegate = _itemSearchDelegate;
@synthesize itemLoadingDelegate = _itemLoadingDelegate;

- (instancetype) initWithLabel: (NSString *) label
            itemSearchDelegate: (id<NSAccessibilityCustomRotorItemSearchDelegate>) itemSearchDelegate
{
    self = [super init];
    if (self == nil)
        return nil;

    _type = NSAccessibilityCustomRotorTypeCustom;
    _label = [label copy];
    _itemSearchDelegate = itemSearchDelegate;
    return self;
}

- (instancetype) initWithRotorType: (NSAccessibilityCustomRotorType) rotorType
                itemSearchDelegate: (id<NSAccessibilityCustomRotorItemSearchDelegate>) itemSearchDelegate
{
    self = [super init];
    if (self == nil)
        return nil;

    _type = rotorType;
    _itemSearchDelegate = itemSearchDelegate;
    return self;
}

- (void) dealloc {
    [_label release];
    [super dealloc];
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@[%p] type: %ld label: %@>", [self class],
                                       self, (long) _type, _label];
}

@end

@implementation NSAccessibilityCustomRotorSearchParameters

@synthesize currentItem = _currentItem;
@synthesize searchDirection = _searchDirection;
@synthesize filterString = _filterString;

- (void) dealloc {
    [_currentItem release];
    [_filterString release];
    [super dealloc];
}

@end

@implementation NSAccessibilityCustomRotorItemResult

@synthesize targetElement = _targetElement;
@synthesize itemLoadingToken = _itemLoadingToken;
@synthesize targetRange = _targetRange;
@synthesize customLabel = _customLabel;

- (instancetype) initWithTargetElement: (id<NSAccessibilityElement>) targetElement {
    self = [super init];
    if (self == nil)
        return nil;

    _targetElement = targetElement;
    return self;
}

- (instancetype) initWithItemLoadingToken: (NSAccessibilityLoadingToken) itemLoadingToken
                              customLabel: (NSString *) customLabel
{
    self = [super init];
    if (self == nil)
        return nil;

    _itemLoadingToken = [itemLoadingToken retain];
    _customLabel = [customLabel copy];
    return self;
}

- (void) dealloc {
    [_itemLoadingToken release];
    [_customLabel release];
    [super dealloc];
}

@end

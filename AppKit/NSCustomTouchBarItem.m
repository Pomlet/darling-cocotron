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

#import <AppKit/NSCustomTouchBarItem.h>
#import <AppKit/NSViewController.h>

@implementation NSCustomTouchBarItem

@synthesize customizationLabel = _customizationLabel;

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

// The label and view controller keys are observed in nibs compiled by ibtool;
// the key for a view without a view controller is our own name in the same
// form; it was not observed in Apple's archives.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) == nil)
        return nil;

    _customizationLabel = [[coder decodeObjectForKey: @"NSTouchBarItemCustomizationLabel"] copy];
    NS_EXTRA(NSCustomTouchBarItem, self)->_viewController =
            [[coder decodeObjectForKey: @"NSCustomTouchBarItemViewController"] retain];
    _view = [[coder decodeObjectForKey: @"NSCustomTouchBarItemView"] retain];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    [coder encodeObject: _customizationLabel forKey: @"NSTouchBarItemCustomizationLabel"];

    NSViewController *controller = [self viewController];
    if (controller != nil)
        [coder encodeObject: controller forKey: @"NSCustomTouchBarItemViewController"];
    else
        [coder encodeObject: _view forKey: @"NSCustomTouchBarItemView"];
}

- (NSViewController *) viewController {
    if (!NS_EXTRA_ALLOCATED(NSCustomTouchBarItem, self))
        return nil;
    return NS_EXTRA(NSCustomTouchBarItem, self)->_viewController;
}

- (void) setViewController: (NSViewController *) controller {
    [controller retain];
    [NS_EXTRA(NSCustomTouchBarItem, self)->_viewController release];
    NS_EXTRA(NSCustomTouchBarItem, self)->_viewController = controller;
}

- (NSView *) view {
    NSViewController *controller = [self viewController];
    return controller != nil ? [controller view] : _view;
}

- (void) setView: (NSView *) view {
    [view retain];
    [_view release];
    _view = view;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSCustomTouchBarItem, self))
        [NS_EXTRA(NSCustomTouchBarItem, self)->_viewController release];
    [_view release];
    [_customizationLabel release];
    [super dealloc];
}

@end

@implementation NSButtonGroupTouchBarItem

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

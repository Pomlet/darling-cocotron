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

#import <AppKit/NSPopoverTouchBarItem.h>

// The state lives in the legacy-ABI extras.
#define POPOVER NS_EXTRA(NSPopoverTouchBarItem, self)

@implementation NSPopoverTouchBarItem

- (id)collapsedRepresentation
{
    return POPOVER->_collapsedRepresentation;
}

- (void)setCollapsedRepresentation:(id)view
{
    if (view == POPOVER->_collapsedRepresentation)
        return;
    [view retain];
    [POPOVER->_collapsedRepresentation release];
    POPOVER->_collapsedRepresentation = view;
}

- (NSTouchBar *)popoverTouchBar
{
    return POPOVER->_popoverTouchBar;
}

- (void)setPopoverTouchBar:(NSTouchBar *)touchBar
{
    if (touchBar == POPOVER->_popoverTouchBar)
        return;
    [touchBar retain];
    [POPOVER->_popoverTouchBar release];
    POPOVER->_popoverTouchBar = touchBar;
}

- (void)dealloc
{
    if (NS_EXTRA_ALLOCATED(NSPopoverTouchBarItem, self)) {
        [POPOVER->_collapsedRepresentation release];
        [POPOVER->_popoverTouchBar release];
    }
    NS_EXTRA_FREE(NSPopoverTouchBarItem, self);
    [super dealloc];
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

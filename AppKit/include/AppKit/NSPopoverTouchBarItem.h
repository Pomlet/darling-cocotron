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

@class NSTouchBar;

@interface NSPopoverTouchBarItem : NSTouchBarItem {
    NS_LEGACY_IVAR_PAD(_NSPopoverTouchBarItemReserved, 40)
    NS_EXTRA_IVARS_BEGIN(NSPopoverTouchBarItem)
        id _collapsedRepresentation;
        NSTouchBar *_popoverTouchBar;
    NS_EXTRA_IVARS_END(NSPopoverTouchBarItem)
}

- (id)collapsedRepresentation;
- (void)setCollapsedRepresentation:(id)view;
- (NSTouchBar *)popoverTouchBar;
- (void)setPopoverTouchBar:(NSTouchBar *)touchBar;
@end

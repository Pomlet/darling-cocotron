/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

// Shared by the accessibility implementations of AppKit's classes
// (NSAccessibilityProtocols.m, NSAccessibilityElement.m); not installed.

#import <AppKit/NSAccessibility.h>
#import <AppKit/NSAccessibilityConstants.h>
#import <Foundation/NSValue.h>

// Values set through the setters, by attribute name. An explicit nil is kept as NSNull,
// so that it still replaces the default.
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityStoredValue(id element, NSString *key, id *value);
__attribute__((visibility("hidden"))) void _NSAccessibilitySetStoredValue(id element, NSString *key, id value);
__attribute__((visibility("hidden"))) void _NSAccessibilityRemoveStoredValue(id element, NSString *key);
__attribute__((visibility("hidden"))) id _NSAccessibilityStoredObject(id element, NSString *key, id fallback);
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityStoredBool(id element, NSString *key, BOOL fallback);
__attribute__((visibility("hidden"))) NSRect _NSAccessibilityStoredRect(id element, NSString *key, NSRect fallback);
// What -accessibilityDocument answers while nothing has been set: nil, except for a window.
__attribute__((visibility("hidden"))) NSString *_NSAccessibilityDefaultDocument(id element);

// The legacy attribute methods read and write through the protocol's methods, so that a
// subclass overriding either kind is seen by both.
__attribute__((visibility("hidden"))) NSArray *_NSAccessibilityLegacyAttributeNames(void);
__attribute__((visibility("hidden"))) id _NSAccessibilityLegacyAttributeValue(id element, NSString *attribute);
// The deepest unignored element under the element that has the keyboard focus, or that
// contains a point in screen coordinates.
__attribute__((visibility("hidden"))) id _NSAccessibilityFocusedUIElement(id element);
__attribute__((visibility("hidden"))) id _NSAccessibilityHitTest(id element, NSPoint point);
__attribute__((visibility("hidden"))) void _NSAccessibilityLegacySetAttributeValue(id element, NSString *attribute, id value);

// Keys for properties without an attribute constant of their own.
#define _NSAccessibilityElementKey @"_NSAccessibilityElement"
#define _NSAccessibilityFrameKey @"_NSAccessibilityFrame"
#define _NSAccessibilityCustomActionsKey @"_NSAccessibilityCustomActions"

// The setters, and the properties that only hold what was set, are the same for every class.
#define ACCESSIBILITY_STORED_OBJECT(type, getter, setter, key)                                      \
    - (type) getter {                                                                               \
        return _NSAccessibilityStoredObject(self, key, nil);                                        \
    }                                                                                               \
    - (void) setter (type) value {                                                                  \
        _NSAccessibilitySetStoredValue(self, key, value);                                           \
    }

#define ACCESSIBILITY_STORED_BOOL(getter, setter, key)                                              \
    - (BOOL) getter {                                                                               \
        return _NSAccessibilityStoredBool(self, key, NO);                                           \
    }                                                                                               \
    - (void) setter (BOOL) value {                                                                  \
        _NSAccessibilitySetStoredValue(self, key, [NSNumber numberWithBool: value]);                \
    }

// Scalar properties hold what was set, boxed, and answer zero otherwise.
#define ACCESSIBILITY_STORED_SCALAR(type, getter, setter, key, box, unbox)                         \
    - (type) getter {                                                                               \
        id value;                                                                                   \
        type zero = {0};                                                                            \
        return _NSAccessibilityStoredValue(self, key, &value) ? [value unbox] : zero;               \
    }                                                                                               \
    - (void) setter (type) value {                                                                  \
        _NSAccessibilitySetStoredValue(self, key, [box value]);                                     \
    }

#define ACCESSIBILITY_STORED_INTEGER(getter, setter, key)                                           \
    ACCESSIBILITY_STORED_SCALAR(NSInteger, getter, setter, key, NSNumber numberWithInteger:,        \
                                integerValue)

#define ACCESSIBILITY_STORED_RANGE(getter, setter, key)                                             \
    ACCESSIBILITY_STORED_SCALAR(NSRange, getter, setter, key, NSValue valueWithRange:, rangeValue)

#define ACCESSIBILITY_SETTER(type, setter, key)                                                     \
    - (void) setter (type) value {                                                                  \
        _NSAccessibilitySetStoredValue(self, key, value);                                           \
    }

// The remaining object-valued NSAccessibility properties, which hold what
// was set and answer nil otherwise.
#define ACCESSIBILITY_STORED_OBJECT_PROPERTIES                                                  \
    ACCESSIBILITY_STORED_OBJECT(NSURL *, accessibilityURL,                                      \
                                setAccessibilityURL:, NSAccessibilityURLAttribute)              \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityNextContents,                           \
                                setAccessibilityNextContents:, NSAccessibilityNextContentsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityOverflowButton,                                \
                                setAccessibilityOverflowButton:, NSAccessibilityOverflowButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityPreviousContents,                       \
                                setAccessibilityPreviousContents:, NSAccessibilityPreviousContentsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilitySearchButton,                                  \
                                setAccessibilitySearchButton:, NSAccessibilitySearchButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilitySearchMenu,                                    \
                                setAccessibilitySearchMenu:, NSAccessibilitySearchMenuAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityShownMenu,                                     \
                                setAccessibilityShownMenu:, NSAccessibilityShownMenuAttribute)  \
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityFilename,                              \
                                setAccessibilityFilename:, NSAccessibilityFilenameAttribute)    \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityChildrenInNavigationOrder,\
                                setAccessibilityChildrenInNavigationOrder:, NSAccessibilityChildrenInNavigationOrderAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityClearButton,                                   \
                                setAccessibilityClearButton:, NSAccessibilityClearButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityCancelButton,                                  \
                                setAccessibilityCancelButton:, NSAccessibilityCancelButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilitySharedFocusElements,                    \
                                setAccessibilitySharedFocusElements:, @"_NSAccessibilitySharedFocusElements")\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityCustomRotors,\
                                setAccessibilityCustomRotors:, @"_NSAccessibilityCustomRotors") \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityUserInputLabels,            \
                                setAccessibilityUserInputLabels:, @"_NSAccessibilityUserInputLabels")\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityAttributedUserInputLabels,\
                                setAccessibilityAttributedUserInputLabels:, @"_NSAccessibilityAttributedUserInputLabels")\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityApplicationFocusedUIElement,                   \
                                setAccessibilityApplicationFocusedUIElement:, @"_NSAccessibilityApplicationFocusedUIElement")\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityMainWindow,                                    \
                                setAccessibilityMainWindow:, NSAccessibilityMainWindowAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityFocusedWindow,                                 \
                                setAccessibilityFocusedWindow:, NSAccessibilityFocusedWindowAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityWindows,                                \
                                setAccessibilityWindows:, NSAccessibilityWindowsAttribute)      \
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityExtrasMenuBar,                                 \
                                setAccessibilityExtrasMenuBar:, @"_NSAccessibilityExtrasMenuBar")\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityMenuBar,                                       \
                                setAccessibilityMenuBar:, NSAccessibilityMenuBarAttribute)      \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityColumnTitles,                           \
                                setAccessibilityColumnTitles:, NSAccessibilityColumnTitlesAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityHorizontalUnitDescription,             \
                                setAccessibilityHorizontalUnitDescription:, NSAccessibilityHorizontalUnitDescriptionAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityVerticalUnitDescription,               \
                                setAccessibilityVerticalUnitDescription:, NSAccessibilityVerticalUnitDescriptionAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityHandles,                                \
                                setAccessibilityHandles:, NSAccessibilityHandlesAttribute)      \
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityWarningValue,                                  \
                                setAccessibilityWarningValue:, NSAccessibilityWarningValueAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityCriticalValue,                                 \
                                setAccessibilityCriticalValue:, NSAccessibilityCriticalValueAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityDisclosedByRow,                                \
                                setAccessibilityDisclosedByRow:, NSAccessibilityDisclosedByRowAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityDisclosedRows,                                 \
                                setAccessibilityDisclosedRows:, NSAccessibilityDisclosedRowsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityMarkerUIElements,                       \
                                setAccessibilityMarkerUIElements:, NSAccessibilityMarkerUIElementsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityMarkerValues,                                  \
                                setAccessibilityMarkerValues:, NSAccessibilityMarkerValuesAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityMarkerGroupUIElement,                          \
                                setAccessibilityMarkerGroupUIElement:, NSAccessibilityMarkerGroupUIElementAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityUnitDescription,                       \
                                setAccessibilityUnitDescription:, NSAccessibilityUnitDescriptionAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityMarkerTypeDescription,                 \
                                setAccessibilityMarkerTypeDescription:, NSAccessibilityMarkerTypeDescriptionAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityHorizontalScrollBar,                           \
                                setAccessibilityHorizontalScrollBar:, NSAccessibilityHorizontalScrollBarAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityVerticalScrollBar,                             \
                                setAccessibilityVerticalScrollBar:, NSAccessibilityVerticalScrollBarAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityAllowedValues,              \
                                setAccessibilityAllowedValues:, NSAccessibilityAllowedValuesAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityLabelUIElements,                        \
                                setAccessibilityLabelUIElements:, NSAccessibilityLabelUIElementsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilitySplitters,                              \
                                setAccessibilitySplitters:, NSAccessibilitySplittersAttribute)  \
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityDecrementButton,                               \
                                setAccessibilityDecrementButton:, NSAccessibilityDecrementButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityIncrementButton,                               \
                                setAccessibilityIncrementButton:, NSAccessibilityIncrementButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityTabs,                                   \
                                setAccessibilityTabs:, NSAccessibilityTabsAttribute)            \
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityHeader,                                        \
                                setAccessibilityHeader:, NSAccessibilityHeaderAttribute)        \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityColumns,                                \
                                setAccessibilityColumns:, NSAccessibilityColumnsAttribute)      \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityRows,                                   \
                                setAccessibilityRows:, NSAccessibilityRowsAttribute)            \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityVisibleRows,                            \
                                setAccessibilityVisibleRows:, NSAccessibilityVisibleRowsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilitySelectedRows,                           \
                                setAccessibilitySelectedRows:, NSAccessibilitySelectedRowsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityVisibleColumns,                         \
                                setAccessibilityVisibleColumns:, NSAccessibilityVisibleColumnsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilitySelectedColumns,                        \
                                setAccessibilitySelectedColumns:, NSAccessibilitySelectedColumnsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityRowHeaderUIElements,                    \
                                setAccessibilityRowHeaderUIElements:, NSAccessibilityRowHeaderUIElementsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilitySelectedCells,                          \
                                setAccessibilitySelectedCells:, NSAccessibilitySelectedCellsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityVisibleCells,                           \
                                setAccessibilityVisibleCells:, NSAccessibilityVisibleCellsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityColumnHeaderUIElements,                 \
                                setAccessibilityColumnHeaderUIElements:, NSAccessibilityColumnHeaderUIElementsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilitySharedTextUIElements,                   \
                                setAccessibilitySharedTextUIElements:, NSAccessibilitySharedTextUIElementsAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilitySelectedText,                          \
                                setAccessibilitySelectedText:, NSAccessibilitySelectedTextAttribute)\
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilitySelectedTextRanges,          \
                                setAccessibilitySelectedTextRanges:, NSAccessibilitySelectedTextRangesAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityToolbarButton,                                 \
                                setAccessibilityToolbarButton:, NSAccessibilityToolbarButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityProxy,                                         \
                                setAccessibilityProxy:, NSAccessibilityProxyAttribute)          \
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityFullScreenButton,                              \
                                setAccessibilityFullScreenButton:, NSAccessibilityFullScreenButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityGrowArea,                                      \
                                setAccessibilityGrowArea:, NSAccessibilityGrowAreaAttribute)    \
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityDefaultButton,                                 \
                                setAccessibilityDefaultButton:, NSAccessibilityDefaultButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityCloseButton,                                   \
                                setAccessibilityCloseButton:, NSAccessibilityCloseButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityZoomButton,                                    \
                                setAccessibilityZoomButton:, NSAccessibilityZoomButtonAttribute)\
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityMinimizeButton,                                \
                                setAccessibilityMinimizeButton:, NSAccessibilityMinimizeButtonAttribute)

#define ACCESSIBILITY_COMMON_METHODS                                                                \
    ACCESSIBILITY_STORED_OBJECT_PROPERTIES                                                      \
    ACCESSIBILITY_STORED_OBJECT(NSAccessibilitySubrole, accessibilitySubrole,                       \
                                setAccessibilitySubrole:, NSAccessibilitySubroleAttribute)          \
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityIdentifier, setAccessibilityIdentifier:,   \
                                NSAccessibilityIdentifierAttribute)                                 \
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityHelp, setAccessibilityHelp:,               \
                                NSAccessibilityHelpAttribute)                                       \
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityValueDescription,                          \
                                setAccessibilityValueDescription:,                                  \
                                NSAccessibilityValueDescriptionAttribute)                           \
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityPlaceholderValue,                          \
                                setAccessibilityPlaceholderValue:,                                  \
                                NSAccessibilityPlaceholderValueAttribute)                           \
    - (id) accessibilityFocusedUIElement {                                                          \
        return _NSAccessibilityFocusedUIElement(self);                                              \
    }                                                                                               \
    - (id) accessibilityHitTest: (NSPoint) point {                                                  \
        return _NSAccessibilityHitTest(self, point);                                                \
    }                                                                                               \
    - (NSString *) accessibilityDocument {                                                          \
        id value;                                                                                   \
        if (_NSAccessibilityStoredValue(self, NSAccessibilityDocumentAttribute, &value))            \
            return value;                                                                           \
        return _NSAccessibilityDefaultDocument(self);                                               \
    }                                                                                               \
    - (void) setAccessibilityDocument: (NSString *) value {                                         \
        _NSAccessibilitySetStoredValue(self, NSAccessibilityDocumentAttribute,                      \
                                       [[value copy] autorelease]);                                 \
    }                                                                                               \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilitySelectedChildren,                           \
                                setAccessibilitySelectedChildren:,                                  \
                                NSAccessibilitySelectedChildrenAttribute)                           \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityVisibleChildren,                            \
                                setAccessibilityVisibleChildren:,                                   \
                                NSAccessibilityVisibleChildrenAttribute)                            \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityContents, setAccessibilityContents:,        \
                                NSAccessibilityContentsAttribute)                                   \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityLinkedUIElements,                           \
                                setAccessibilityLinkedUIElements:,                                  \
                                NSAccessibilityLinkedUIElementsAttribute)                           \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityServesAsTitleForUIElements,                 \
                                setAccessibilityServesAsTitleForUIElements:,                        \
                                NSAccessibilityServesAsTitleForUIElementsAttribute)                 \
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityTitleUIElement, setAccessibilityTitleUIElement:,   \
                                NSAccessibilityTitleUIElementAttribute)                             \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityCustomActions,                              \
                                setAccessibilityCustomActions:, _NSAccessibilityCustomActionsKey)   \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityFocused, setAccessibilityFocused:,                     \
                              NSAccessibilityFocusedAttribute)                                      \
    ACCESSIBILITY_STORED_BOOL(isAccessibilitySelected, setAccessibilitySelected:,                   \
                              NSAccessibilitySelectedAttribute)                                     \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityRequired, setAccessibilityRequired:,                   \
                              NSAccessibilityRequiredAttribute)                                     \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityExpanded, setAccessibilityExpanded:,                   \
                              NSAccessibilityExpandedAttribute)                                     \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityEdited, setAccessibilityEdited:,                       \
                              NSAccessibilityEditedAttribute)                                       \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityProtectedContent, setAccessibilityProtectedContent:,   \
                              @"_NSAccessibilityProtectedContent")                                  \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityAlternateUIVisible, setAccessibilityAlternateUIVisible:,\
                              @"_NSAccessibilityAlternateUIVisible")                                \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityHidden, setAccessibilityHidden:,                       \
                              NSAccessibilityHiddenAttribute)                                       \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityFrontmost, setAccessibilityFrontmost:,                 \
                              NSAccessibilityFrontmostAttribute)                                    \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityOrderedByRow, setAccessibilityOrderedByRow:,           \
                              NSAccessibilityOrderedByRowAttribute)                                 \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityDisclosed, setAccessibilityDisclosed:,                 \
                              NSAccessibilityDisclosingAttribute)                                   \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityModal, setAccessibilityModal:,                         \
                              NSAccessibilityModalAttribute)                                        \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityMain, setAccessibilityMain:,                           \
                              NSAccessibilityMainAttribute)                                         \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityMinimized, setAccessibilityMinimized:,                 \
                              NSAccessibilityMinimizedAttribute)                                    \
    ACCESSIBILITY_STORED_INTEGER(accessibilityOrientation, setAccessibilityOrientation:,            \
                                 NSAccessibilityOrientationAttribute)                               \
    ACCESSIBILITY_STORED_INTEGER(accessibilityHorizontalUnits, setAccessibilityHorizontalUnits:,    \
                                 NSAccessibilityHorizontalUnitsAttribute)                           \
    ACCESSIBILITY_STORED_INTEGER(accessibilityVerticalUnits, setAccessibilityVerticalUnits:,        \
                                 NSAccessibilityVerticalUnitsAttribute)                             \
    ACCESSIBILITY_STORED_INTEGER(accessibilityUnits, setAccessibilityUnits:,                        \
                                 NSAccessibilityUnitsAttribute)                                     \
    ACCESSIBILITY_STORED_INTEGER(accessibilityRulerMarkerType, setAccessibilityRulerMarkerType:,    \
                                 NSAccessibilityMarkerTypeAttribute)                                \
    ACCESSIBILITY_STORED_INTEGER(accessibilitySortDirection, setAccessibilitySortDirection:,        \
                                 NSAccessibilitySortDirectionAttribute)                             \
    ACCESSIBILITY_STORED_INTEGER(accessibilityDisclosureLevel, setAccessibilityDisclosureLevel:,    \
                                 NSAccessibilityDisclosureLevelAttribute)                           \
    ACCESSIBILITY_STORED_INTEGER(accessibilityColumnCount, setAccessibilityColumnCount:,            \
                                 NSAccessibilityColumnCountAttribute)                               \
    ACCESSIBILITY_STORED_INTEGER(accessibilityRowCount, setAccessibilityRowCount:,                  \
                                 NSAccessibilityRowCountAttribute)                                  \
    ACCESSIBILITY_STORED_INTEGER(accessibilityIndex, setAccessibilityIndex:,                        \
                                 NSAccessibilityIndexAttribute)                                     \
    ACCESSIBILITY_STORED_INTEGER(accessibilityInsertionPointLineNumber,                             \
                                 setAccessibilityInsertionPointLineNumber:,                         \
                                 NSAccessibilityInsertionPointLineNumberAttribute)                  \
    ACCESSIBILITY_STORED_INTEGER(accessibilityNumberOfCharacters,                                   \
                                 setAccessibilityNumberOfCharacters:,                               \
                                 NSAccessibilityNumberOfCharactersAttribute)                        \
    ACCESSIBILITY_STORED_SCALAR(float, accessibilityLabelValue, setAccessibilityLabelValue:,        \
                                NSAccessibilityLabelValueAttribute, NSNumber numberWithFloat:,      \
                                floatValue)                                                         \
    ACCESSIBILITY_STORED_SCALAR(NSPoint, accessibilityActivationPoint,                              \
                                setAccessibilityActivationPoint:,                                   \
                                NSAccessibilityActivationPointAttribute, NSValue valueWithPoint:,   \
                                pointValue)                                                         \
    ACCESSIBILITY_STORED_RANGE(accessibilityRowIndexRange, setAccessibilityRowIndexRange:,          \
                               NSAccessibilityRowIndexRangeAttribute)                               \
    ACCESSIBILITY_STORED_RANGE(accessibilityColumnIndexRange, setAccessibilityColumnIndexRange:,    \
                               NSAccessibilityColumnIndexRangeAttribute)                            \
    ACCESSIBILITY_STORED_RANGE(accessibilitySharedCharacterRange,                                   \
                               setAccessibilitySharedCharacterRange:,                               \
                               NSAccessibilitySharedCharacterRangeAttribute)                        \
    ACCESSIBILITY_STORED_RANGE(accessibilityVisibleCharacterRange,                                  \
                               setAccessibilityVisibleCharacterRange:,                              \
                               NSAccessibilityVisibleCharacterRangeAttribute)                       \
    ACCESSIBILITY_STORED_RANGE(accessibilitySelectedTextRange, setAccessibilitySelectedTextRange:,  \
                               NSAccessibilitySelectedTextRangeAttribute)                           \
    ACCESSIBILITY_SETTER(NSAccessibilityRole, setAccessibilityRole:, NSAccessibilityRoleAttribute)  \
    ACCESSIBILITY_SETTER(NSString *, setAccessibilityLabel:, NSAccessibilityDescriptionAttribute)   \
    ACCESSIBILITY_SETTER(NSString *, setAccessibilityTitle:, NSAccessibilityTitleAttribute)         \
    ACCESSIBILITY_SETTER(id, setAccessibilityValue:, NSAccessibilityValueAttribute)                 \
    ACCESSIBILITY_SETTER(id, setAccessibilityMinValue:, NSAccessibilityMinValueAttribute)           \
    ACCESSIBILITY_SETTER(id, setAccessibilityMaxValue:, NSAccessibilityMaxValueAttribute)           \
    ACCESSIBILITY_SETTER(NSArray *, setAccessibilityChildren:, NSAccessibilityChildrenAttribute)    \
    ACCESSIBILITY_SETTER(id, setAccessibilityParent:, NSAccessibilityParentAttribute)               \
    ACCESSIBILITY_SETTER(id, setAccessibilityWindow:, NSAccessibilityWindowAttribute)               \
    ACCESSIBILITY_SETTER(id, setAccessibilityTopLevelUIElement:,                                    \
                         NSAccessibilityTopLevelUIElementAttribute)                                 \
    ACCESSIBILITY_SETTER(NSString *, setAccessibilityRoleDescription:,                              \
                         NSAccessibilityRoleDescriptionAttribute)                                   \
    - (NSString *) accessibilityRoleDescription {                                                   \
        id value;                                                                                   \
        if (_NSAccessibilityStoredValue(self, NSAccessibilityRoleDescriptionAttribute, &value))     \
            return value;                                                                           \
        return NSAccessibilityRoleDescription([self accessibilityRole],                             \
                                              [self accessibilitySubrole]);                         \
    }                                                                                               \
    - (id) accessibilityMinValue {                                                                  \
        return _NSAccessibilityStoredObject(self, NSAccessibilityMinValueAttribute, nil);           \
    }                                                                                               \
    - (id) accessibilityMaxValue {                                                                  \
        return _NSAccessibilityStoredObject(self, NSAccessibilityMaxValueAttribute, nil);           \
    }                                                                                               \
    - (void) setAccessibilityEnabled: (BOOL) value {                                                \
        _NSAccessibilitySetStoredValue(self, NSAccessibilityEnabledAttribute, [NSNumber numberWithBool: value]); \
    }                                                                                               \
    - (BOOL) accessibilityIsIgnored {                                                               \
        return ![self isAccessibilityElement];                                                      \
    }                                                                                               \
    - (NSArray *) accessibilityAttributeNames {                                                     \
        return _NSAccessibilityLegacyAttributeNames();                                              \
    }                                                                                               \
    - (id) accessibilityAttributeValue: (NSString *) attribute {                                    \
        return _NSAccessibilityLegacyAttributeValue(self, attribute);                               \
    }                                                                                               \
    - (BOOL) accessibilityIsAttributeSettable: (NSString *) attribute {                             \
        return NO;                                                                                  \
    }                                                                                               \
    - (void) accessibilitySetValue: (id) value forAttribute: (NSString *) attribute {               \
        _NSAccessibilityLegacySetAttributeValue(self, attribute, value);                            \
    }                                                                                               \
    - (NSArray *) accessibilityParameterizedAttributeNames {                                        \
        return [NSArray array];                                                                     \
    }                                                                                               \
    - (NSArray *) accessibilityActionNames {                                                        \
        return [NSArray array];                                                                     \
    }                                                                                               \
    - (NSString *) accessibilityActionDescription: (NSString *) action {                            \
        return NSAccessibilityActionDescription(action);                                            \
    }                                                                                               \
    - (void) accessibilityPerformAction: (NSString *) action {                                      \
    }

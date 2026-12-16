/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>, 2008
Johannes Fortmann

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

#import <AppKit/NSAlert.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSDisplay.h>
#import "DarlingPortalFileChooser.h"
#import <AppKit/NSRaise.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSOutlineView.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSSavePanel.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWorkspace.h>
#import "_NSFileSystemDataSource.h"
#import "_NSSavePanelNavigation.h"
#import <CoreServices/CoreServices.h>

@interface NSApplication (NSSavePanelModalSessions)
- (BOOL) _stopModalForWindow: (NSWindow *) window returnCode: (NSModalResponse) code;
@end

// UTType; Darling's UTType may not implement it.
@interface NSObject (NSSavePanelContentTypes)
+ (id) typeWithIdentifier: (NSString *) identifier;
+ (id) typeWithFilenameExtension: (NSString *) extension;
- (NSString *) identifier;
- (NSString *) preferredFilenameExtension;
- (BOOL) conformsToType: (id) type;
- (NSString *) localizedDescription;
@end

@implementation NSSavePanel

@synthesize showsHiddenFiles=_showsHiddenFiles;
@dynamic delegate; // the window's, typed here as an NSOpenSavePanelDelegate
@synthesize canSelectHiddenExtension = _canSelectHiddenExtension;
@synthesize extensionHidden = _extensionHidden;

// Like macOS, panels start in ~/Documents when there is one.
static NSString *defaultDirectory(void) {
    NSString *documents =
            [NSHomeDirectory() stringByAppendingPathComponent: @"Documents"];
    BOOL isDirectory = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath: documents
                                             isDirectory: &isDirectory] &&
        isDirectory)
        return documents;
    return NSHomeDirectory();
}

// QUIRK: a save panel is titled, not resizable, and shows its title; its prompt is "Save" and its message
// is empty, with no other style bits. Not documented. Evidence: black-box observation of -title, -prompt,
// -message, -styleMask and -titleVisibility of a new save panel on macOS 10.14.4 (tier 2).
// Test: appkit-panel-default-values.m
- (id) resetToDefaultValues {
    NSBundle *bundle = [NSBundle bundleForClass: [NSSavePanel class]];
    NSString *save = NSLocalizedStringFromTableInBundle(@"Save", nil, bundle, @"The title of the save panel");
    [self setStyleMask: NSWindowStyleMaskTitled];
    [self setTitleVisibility: NSWindowTitleVisible];
    [self setTitle: save];
    [self setPrompt: save];
    [self setMessage: @""];
    [self setNameFieldStringValue: @""];
    [self _setFilename: @""];
    [self setDirectory: defaultDirectory()];
    [self setAllowedFileTypes: nil];
    [self setAllowsOtherFileTypes: NO];
    _treatsFilePackagesAsDirectories = NO;
    [self setAccessoryView: nil];
    _showsHiddenFiles = false;
    // QUIRK: a new save panel allows making folders (canCreateDirectories is YES). Not documented.
    // Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2).
    // Test: appkit-panel-create-directories.m
    _canCreateDirectories = YES;
    [self setShowsContentTypes: NO];
    return self;
}

static NSSavePanel *_newPanel = nil;

+ (void) set_newPanel: (NSSavePanel *) newPanel {
    _newPanel = newPanel;
}

+ (NSSavePanel *) savePanel {
    if ([[NSDisplay currentDisplay] implementsCustomPanelForClass: self]) {
        _newPanel = [[self alloc]
                initWithContentRect: NSMakeRect(0, 0, 1, 1)
                          styleMask: NSTitledWindowMask | NSResizableWindowMask
                            backing: NSBackingStoreBuffered
                              defer: YES];
    } else {
        [NSBundle loadNibNamed: @"NSSavePanel" owner: self];
        [_newPanel _addNameField];
        [_newPanel _installNavigation];
    }
    // FIXME: release it?
    return [_newPanel resetToDefaultValues];
}

// The panel nib only has a file browser; saving also needs a field for the new file's name.
- (void) _addNameField {
    const CGFloat height = 22, spacing = 8, labelWidth = 64;
    NSScrollView *browser = [_outlineView enclosingScrollView];
    NSRect frame = [browser frame];
    frame.size.height -= height + spacing;
    [browser setFrame: frame];

    NSRect row = NSMakeRect(NSMinX(frame), NSMaxY(frame) + spacing, labelWidth,
                            height);
    NSTextField *label = [[[NSTextField alloc] initWithFrame: row] autorelease];
    [label setStringValue: NSLocalizedStringFromTableInBundle(
                                   @"Save As:", nil,
                                   [NSBundle bundleForClass: [NSSavePanel class]],
                                   @"The label of the save panel's name field")];
    [label setEditable: NO];
    [label setSelectable: NO];
    [label setBezeled: NO];
    [label setDrawsBackground: NO];
    [label setAutoresizingMask: NSViewMinYMargin];
    [[browser superview] addSubview: label];

    row.origin.x += labelWidth;
    row.size.width = NSWidth(frame) - labelWidth;
    _nameField = [[NSTextField alloc] initWithFrame: row];
    [_nameField setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
    [_nameField setTarget: self];
    [_nameField setAction: @selector(_selectFile:)];
    [[browser superview] addSubview: _nameField];
}

// The folder navigation controls of the nib-based panel; see _NSSavePanelNavigation.
- (void) _installNavigation {
    if (_outlineView == nil)
        return;
    _NSSavePanelNavigation *navigation =
            [[_NSSavePanelNavigation alloc] initWithPanel: self
                                              outlineView: _outlineView
                                                nameField: _nameField];
    [navigation installLayout];
    [navigation release]; // owned by the panel now
}

- (void) setShowsHiddenFiles: (BOOL) flag {
    _showsHiddenFiles = flag;
    [[_NSSavePanelNavigation navigationForPanel: self] refreshList];
}

- (void) validateVisibleColumns {
    [[_NSSavePanelNavigation navigationForPanel: self] revalidateList];
}

- (BOOL) performKeyEquivalent: (NSEvent *) event {
    if ([[_NSSavePanelNavigation navigationForPanel: self]
                handleKeyEquivalent: event])
        return YES;
    return [super performKeyEquivalent: event];
}

- (BOOL) _packageAtURL: (NSURL *) url {
    return !_treatsFilePackagesAsDirectories &&
           [[NSWorkspace sharedWorkspace] isFilePackageAtPath: [url path]];
}

// A save panel lists files, but only folders can be entered.
- (BOOL) _canSelectURL: (NSURL *) url isDirectory: (BOOL) isDirectory {
    return isDirectory && ![self _packageAtURL: url];
}

- (void) _navigationSelectionChanged {
    id delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(panelSelectionDidChange:)])
        [delegate panelSelectionDidChange: self];
}

- (void) ok: (id) sender {
    [self _selectFile: sender];
}

- (void) cancel: (id) sender {
    [self _cancel: sender];
}

- init {
    [self release];
    return [[NSSavePanel savePanel] retain];
}

- (void) dealloc {
    // while the views are still alive: the navigation object is released after them
    [[_NSSavePanelNavigation navigationForPanel: self] detachFromViews];
    [_dialogTitle release];
    [_nameFieldStringValue release];
    [_filename release];
    [_directory release];
    [_allowedFileTypes release];
    [_allowedContentTypes release];
    [_currentContentType release];
    [_contentTypeLabel release];
    [_contentTypePopUp release];
    [_accessoryView release];
    [_nameField release];
    [_sheetCompletionHandler release];
    [_modelessCompletionHandler release];
    [super dealloc];
}

- (void) _setFilename: (NSString *) filename {
    @synchronized(self) {
        if (filename != _filename) {
            [_filename release];
            _filename = [filename copy];
            if (_filename == nil) {
                _filename = @"";
            }
        }
    }
}

- (NSURL *) URL {
    NSString *fn = [self filename];
    return (fn != nil && [fn length] > 0) ? [NSURL fileURLWithPath: fn] : nil;
}

- (NSString *) filename {
    id ret = nil;
    @synchronized(self) {
        ret = [[_filename copy] autorelease];
    }
    return ret;
}

- (NSString *) nameFieldStringValue {
    if (_nameField != nil) {
        [_nameField validateEditing];
        return [_nameField stringValue];
    }
    return [[_nameFieldStringValue copy] autorelease];
}

- (void) setNameFieldStringValue: (NSString *) value {
    [_nameFieldStringValue release];
    _nameFieldStringValue = [value copy];

    if (_nameFieldStringValue == nil) {
        _nameFieldStringValue = @"";
    }
    [_nameField setStringValue: _nameFieldStringValue];
}

// The directory selected in the browser, the one holding a selected file, or the panel's directory.
- (NSString *) _selectedDirectory {
    NSInteger row = [_outlineView selectedRow];
    if (row < 0)
        return _directory;

    NSString *path = [[_outlineView itemAtRow: row] path];
    BOOL isDirectory = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath: path
                                             isDirectory: &isDirectory] &&
        isDirectory)
        return path;
    return [path stringByDeletingLastPathComponent];
}

// An allowed file type is a uniform type identifier when the system knows it as one, any other a filename
// extension, which may have several parts such as "tar.gz".
static BOOL isTypeIdentifier(NSString *type) {
    if ([type rangeOfString: @"."].location == NSNotFound)
        return NO;
    return UTTypeIsDeclared((CFStringRef) type) || UTTypeIsDynamic((CFStringRef) type);
}

// Whether a filename extension is one of an allowed type: the same extension,
// or for a type identifier, an extension whose type conforms to it.
static BOOL extensionIsOfAllowedType(NSString *extension, NSString *type) {
    if ([extension length] == 0)
        return NO;
    if (!isTypeIdentifier(type))
        return [type caseInsensitiveCompare: extension] == NSOrderedSame;

    CFStringRef identifier = UTTypeCreatePreferredIdentifierForTag(
            kUTTagClassFilenameExtension, (CFStringRef) extension, NULL);
    if (identifier == NULL)
        return NO;
    BOOL conforms = UTTypeConformsTo(identifier, (CFStringRef) type);
    CFRelease(identifier);
    return conforms;
}

// The extension a name gets for an allowed type: the type itself, or for a
// type identifier, its preferred filename extension (nil when it has none).
static NSString *extensionForAllowedType(NSString *type) {
    if (!isTypeIdentifier(type))
        return type;
    CFStringRef tag = UTTypeCopyPreferredTagWithClass(
            (CFStringRef) type, kUTTagClassFilenameExtension);
    return [(NSString *) tag autorelease];
}

// The preferred filename extension of a content type, or nil.
static NSString *contentTypeExtension(id type) {
    if (![type respondsToSelector: @selector(identifier)])
        return nil;
    NSString *extension = extensionForAllowedType([type identifier]);
    return [extension length] > 0 ? extension : nil;
}

// Whether the system knows a type for the extension, as opposed to making up a dynamic one.
static BOOL extensionIsRecognized(NSString *extension) {
    CFStringRef identifier = UTTypeCreatePreferredIdentifierForTag(
            kUTTagClassFilenameExtension, (CFStringRef) extension, NULL);
    if (identifier == NULL)
        return NO;
    BOOL recognized = ![(NSString *) identifier hasPrefix: @"dyn."];
    CFRelease(identifier);
    return recognized;
}

- (NSArray *) _allowedTypesForSaving {
    return [self allowedFileTypes];
}

- (BOOL) _isAllowedExtension: (NSString *) extension {
    for (NSString *type in [self _allowedTypesForSaving]) {
        if (extensionIsOfAllowedType(extension, type))
            return YES;
    }
    return NO;
}

// Whether the name ends in an allowed extension, including one of several parts that pathExtension splits.
- (BOOL) _hasAllowedExtension: (NSString *) name {
    if ([self _isAllowedExtension: [name pathExtension]])
        return YES;

    for (NSString *type in [self _allowedTypesForSaving]) {
        NSString *suffix = [@"." stringByAppendingString: type];
        if (!isTypeIdentifier(type) && [name length] > [suffix length] &&
            [name rangeOfString: suffix options: NSCaseInsensitiveSearch | NSBackwardsSearch | NSAnchoredSearch]
                    .location != NSNotFound)
            return YES;
    }
    return NO;
}

// A file matches an allowed extension (also one of several parts), or has a type conforming to an allowed type
// identifier or content type.
- (BOOL) _fileURLMatchesAllowedTypes: (NSURL *) url {
    if ([[self allowedFileTypes] count] == 0 && [_allowedContentTypes count] == 0)
        return YES;
    if ([self _hasAllowedExtension: [url lastPathComponent]])
        return YES;

    NSString *extension = [url pathExtension];
    for (id type in _allowedContentTypes) {
        if (extensionIsOfAllowedType(extension, [type identifier]))
            return YES;
    }
    return NO;
}

// Like macOS, a name without an allowed extension gets the extension of the
// current content type, or else of the first allowed type that has one.
- (NSString *) _nameWithAllowedExtension: (NSString *) name {
    NSArray *types = [self _allowedTypesForSaving];
    if ([types count] == 0)
        return name;

    NSString *extension = [name pathExtension];
    if (_allowsOtherFileTypes && [extension length] > 0)
        return name;
    if ([self _hasAllowedExtension: name])
        return name;
    return [self _nameAppendingAllowedExtension: name];
}

- (NSString *) _nameAppendingAllowedExtension: (NSString *) name {
    NSArray *types = [self _allowedTypesForSaving];
    NSString *current = contentTypeExtension(_currentContentType);
    if (current != nil)
        return [name stringByAppendingPathExtension: current];
    for (NSString *type in types) {
        NSString *allowed = extensionForAllowedType(type);
        if ([allowed length] > 0)
            return [name stringByAppendingPathExtension: allowed];
    }
    return name;
}

// The paths of the rows selected in the file browser, in row order.
- (NSArray *) _selectedPaths {
    NSMutableArray *paths = [NSMutableArray array];
    NSIndexSet *rows = [_outlineView selectedRowIndexes];
    for (NSUInteger row = [rows firstIndex]; row != NSNotFound;
         row = [rows indexGreaterThanIndex: row]) {
        id item = [_outlineView itemAtRow: row];
        if ([item isKindOfClass: [NSURL class]] && [[item path] length] > 0)
            [paths addObject: [item path]];
    }
    return paths;
}

// What a panel without a name field accepts: the selected rows. Empty when
// there is nothing to accept, and the panel then stays up.
- (NSArray *) _acceptablePaths {
    return [self _selectedPaths];
}

- (void) _setAcceptedPaths: (NSArray *) paths {
    [self _setFilename: [paths firstObject]];
}

// Asks the delegate whether each chosen URL is acceptable; the panel stays up when one is not.
- (BOOL) _validatePaths: (NSArray *) paths {
    id delegate = [self delegate];
    if (![delegate respondsToSelector: @selector(panel:validateURL:error:)])
        return YES;
    for (NSString *path in paths) {
        NSError *error = nil;
        if (![delegate panel: self
                  validateURL: [NSURL fileURLWithPath: path]
                        error: &error]) {
            if (error != nil)
                [NSApp presentError: error];
            else
                NSBeep();
            return NO;
        }
    }
    return YES;
}

// A recognized extension that is not allowed makes the panel ask: use an allowed one, or, when other types are
// allowed, the one typed (https://developer.apple.com/documentation/appkit/nssavepanel/allowsotherfiletypes).
// Using the allowed one swaps it for the typed one, as choosing a content type does; the docs don't say, so this
// is inference from the button's wording. Returns the name to save under, or nil when the user cancels.
- (NSString *) _nameAskingAboutExtension: (NSString *) name {
    NSString *extension = [name pathExtension];
    if ([[self _allowedTypesForSaving] count] == 0 || [extension length] == 0 ||
        [self _hasAllowedExtension: name] || !extensionIsRecognized(extension))
        return [self _nameWithAllowedExtension: name];

    NSString *stem = [name stringByDeletingPathExtension];
    NSString *allowedName = [self _nameAppendingAllowedExtension: stem];
    NSString *allowed = [allowedName pathExtension];
    if ([allowed length] == 0 || [allowedName isEqualToString: stem])
        return name;

    NSBundle *bundle = [NSBundle bundleForClass: [NSSavePanel class]];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText: [NSString stringWithFormat:
            NSLocalizedStringFromTableInBundle(@"This document can’t be saved with the extension “.%@”.", nil,
                                               bundle, @"Asks about an extension that is not allowed"),
            extension]];
    [alert setInformativeText: [NSString stringWithFormat:
            NSLocalizedStringFromTableInBundle(@"Its extension has to be “.%@”.", nil, bundle,
                                               @"Asks about an extension that is not allowed"),
            allowed]];
    [alert addButtonWithTitle: [NSString stringWithFormat:
            NSLocalizedStringFromTableInBundle(@"Use .%@", nil, bundle, @"Saves with that extension"), allowed]];
    [alert addButtonWithTitle: NSLocalizedStringFromTableInBundle(
            @"Cancel", nil, bundle, @"Keeps the panel open")];
    if (_allowsOtherFileTypes)
        [alert addButtonWithTitle: [NSString stringWithFormat:
                NSLocalizedStringFromTableInBundle(@"Use .%@", nil, bundle, @"Saves with that extension"),
                extension]];

    NSModalResponse response = [self _runConfirmation: alert];
    if (response == NSAlertFirstButtonReturn)
        return allowedName;
    if (response == NSAlertThirdButtonReturn)
        return name;
    return nil;
}

// Runs a question the panel asks before it saves; ending the panel answers it Cancel. A panel that is a sheet
// can also end through its window (-[NSWindow endSheet:], closing the window), which posts
// NSWindowDidEndSheetNotification.
- (NSModalResponse) _runConfirmation: (NSAlert *) alert {
    NSWindow *parent = [self sheetParent];
    id observer = nil;
    if (parent != nil)
        observer = [[NSNotificationCenter defaultCenter] addObserverForName: NSWindowDidEndSheetNotification
                                                                     object: parent
                                                                      queue: nil
                                                                 usingBlock: ^(NSNotification *note) {
            if ([self sheetParent] != parent)
                [self _dismissConfirmation];
        }];

    _confirmation = alert;
    NSModalResponse response = [alert runModal];
    _confirmation = nil;

    if (observer != nil)
        [[NSNotificationCenter defaultCenter] removeObserver: observer];
    return response;
}

// Like macOS, asks before a save replaces an existing file.
- (BOOL) _confirmReplacingPath: (NSString *) path {
    NSBundle *bundle = [NSBundle bundleForClass: [NSSavePanel class]];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert setMessageText: [NSString stringWithFormat:
            NSLocalizedStringFromTableInBundle(@"A file named “%@” already exists.", nil, bundle,
                                               @"Asks before a save replaces a file"),
            [path lastPathComponent]]];
    [alert setInformativeText: NSLocalizedStringFromTableInBundle(
            @"Do you want to replace it?", nil, bundle, @"Asks before a save replaces a file")];
    [alert addButtonWithTitle: NSLocalizedStringFromTableInBundle(
            @"Replace", nil, bundle, @"Replaces the existing file")];
    [alert addButtonWithTitle: NSLocalizedStringFromTableInBundle(
            @"Cancel", nil, bundle, @"Keeps the existing file")];
    return [self _runConfirmation: alert] == NSAlertFirstButtonReturn;
}

- (IBAction) _selectFile: (id) sender {
    if (_nameField == nil) {
        NSArray *paths = [self _acceptablePaths];
        if ([paths count] == 0) {
            // Nothing to accept, but a selected folder is opened instead.
            NSURL *folder = [[_NSSavePanelNavigation navigationForPanel: self]
                    selectedFolderToOpen];
            if (folder != nil)
                [self setDirectory: [folder path]];
            else
                NSBeep();
            return;
        }
        if (![self _validatePaths: paths])
            return;
        [self _setAcceptedPaths: paths];
    } else {
        NSString *name = [self nameFieldStringValue];
        if ([name length] == 0) {
            NSURL *folder = [[_NSSavePanelNavigation navigationForPanel: self]
                    selectedFolderToOpen];
            if (folder != nil) {
                [self setDirectory: [folder path]];
                return;
            }
            [_nameField selectText: self];
            NSBeep();
            return;
        }
        // A chosen content type outside the allowed ones is not saved unless other types are allowed. The docs
        // don't cover this; it is inference from the allowed-types contract.
        if (!_allowsOtherFileTypes && _currentContentType != nil && [_allowedContentTypes count] > 0 &&
            ![self _allowsContentType: _currentContentType]) {
            NSBeep();
            return;
        }

        // Like macOS, a typed path starting with / or ~ names the folder too. A relative name that climbs out of
        // the shown folder is refused; the docs don't cover it, so this is the conservative reading.
        NSString *path = [name stringByExpandingTildeInPath];
        if (![path isAbsolutePath]) {
            if ([[name pathComponents] containsObject: @".."]) {
                [_nameField selectText: self];
                NSBeep();
                return;
            }
            path = [[self _selectedDirectory]
                    stringByAppendingPathComponent: name];
        }

        // A typed folder name opens the folder instead of saving over it.
        BOOL isDirectory = NO;
        if ([[NSFileManager defaultManager] fileExistsAtPath: path isDirectory: &isDirectory] &&
            isDirectory && ![self _packageAtURL: [NSURL fileURLWithPath: path]]) {
            [self setDirectory: path];
            [self setNameFieldStringValue: @""];
            return;
        }

        NSString *saved = [self _nameAskingAboutExtension: [path lastPathComponent]];
        if (saved == nil)
            return;
        NSString *target = [[path stringByDeletingLastPathComponent] stringByAppendingPathComponent: saved];
        if ([[NSFileManager defaultManager] fileExistsAtPath: target isDirectory: &isDirectory]) {
            if (isDirectory && ![self _packageAtURL: [NSURL fileURLWithPath: target]]) {
                NSBeep();
                return;
            }
            if (![self _confirmReplacingPath: target])
                return;
        }
        if (![self _validatePaths: @[ target ]])
            return;
        [self _setFilename: target];
    }

    [self _endWithCode: NSOKButton];
}

- (IBAction) _cancel: (id) sender {
    [self _endWithCode: NSCancelButton];
}

- (void) cancelOperation: (id) sender {
    [self _cancel: sender];
}

// A panel that ends while it asks a question before saving takes the question down with it, as a
// sheet goes with its window; the question is answered Cancel, so the save does not happen.
- (void) _dismissConfirmation {
    NSWindow *window = [_confirmation window];

    if (window != nil && [NSApp _stopModalForWindow: window returnCode: NSAlertSecondButtonReturn])
        [window orderOut: nil];
}

- (void) _endWithCode: (NSModalResponse) code {
    [self _dismissConfirmation];
    [[_NSSavePanelNavigation navigationForPanel: self] panelDidEnd];
    if (_runsAsSheet) {
        [NSApp endSheet: self returnCode: code];
    } else if (_runsModeless) {
        void (^handler)(NSModalResponse) = _modelessCompletionHandler;
        _modelessCompletionHandler = nil;
        _runsModeless = NO;
        [self orderOut: nil];
        if (handler != nil) {
            handler(code);
            [handler release];
        }
    } else {
        // Whoever ran the session dismisses the panel, as the legacy delegate is told before that.
        [NSApp _stopModalForWindow: self returnCode: code];
    }
}

// Closing a running panel dismisses it as Cancel does. Its completion handler can present it again, which
// leaves it open.
- (void) close {
    if (_runsAsSheet || _runsModeless) {
        [self _endWithCode: NSCancelButton];
        if (_runsAsSheet || _runsModeless)
            return;
    } else {
        [self _dismissConfirmation];
        [NSApp _stopModalForWindow: self returnCode: NSCancelButton];
    }
    [super close];
}

// Presents the panel as a modeless window and returns at once; the handler
// gets the button the user pressed once the panel is dismissed. A display
// with its own panels has no modeless form, so it runs them modally.
- (void) beginWithCompletionHandler: (void (^)(NSModalResponse result)) handler {
    if (_runsAsSheet || _runsModeless)
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[%@ %@]: the panel is already running",
                            [self class], NSStringFromSelector(_cmd)];
    if ([[NSDisplay currentDisplay]
                implementsCustomPanelForClass: [self class]]) {
        NSModalResponse result = [self runModal];
        if (handler != nil)
            handler(result);
        return;
    }
    if (DarlingPortalBegin(self, nil, handler))
        return;

    _modelessCompletionHandler = [handler copy];
    _runsModeless = YES;
    [self _panelWillShow];
    [self center];
    [_nameField selectText: self];
    [self makeKeyAndOrderFront: nil];
}

- (void) setNameFieldLabel: (NSString *) label {
}

- (NSString *) nameFieldLabel {
    return @"";
}

- (void) setShowsTagField: (BOOL) flag {
}

- (BOOL) showsTagField {
    return NO;
}

- (void) setTagNames: (NSArray *) names {
    (void)names;
}

- (NSArray *) tagNames {
    return [NSArray array];
}

- (void) setExtensionHidden: (BOOL) flag {
}

- (BOOL) isExtensionHidden {
    return NO;
}

- (void) setCanSelectHiddenExtension: (BOOL) flag {
}

- (BOOL) canSelectHiddenExtension {
    return NO;
}

- (void) beginSheetModalForWindow: (NSWindow *) window
                completionHandler: (void (^)(NSModalResponse result)) handler
{
    if (_runsAsSheet || _runsModeless)
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[%@ %@]: the panel is already running",
                            [self class], NSStringFromSelector(_cmd)];
    if (window == nil) {
        NSModalResponse result = [self runModal];
        if (handler != nil)
            handler(result);
        return;
    }

    // The portal's dialog is a window of its own, made a child of the window.
    if (DarlingPortalBegin(self, window, handler))
        return;

    _sheetCompletionHandler = [handler copy];
    _styleMaskBeforeSheet = [self styleMask];
    _runsAsSheet = YES;
    [self _panelWillShow];
    [NSApp beginSheet: self
            modalForWindow: window
             modalDelegate: self
            didEndSelector: @selector(_sheetDidEnd:returnCode:contextInfo:)
               contextInfo: NULL];
}

- (void) _sheetDidEnd: (NSWindow *) sheet
           returnCode: (NSModalResponse) code
          contextInfo: (void *) info
{
    void (^handler)(NSModalResponse) = _sheetCompletionHandler;
    [self _dismissConfirmation];
    _sheetCompletionHandler = nil;
    _runsAsSheet = NO;
    [self orderOut: nil];
    [self setStyleMask: _styleMaskBeforeSheet];
    if (handler != nil) {
        handler(code);
        [handler release];
    }
}

- (NSInteger) runModalForDirectory: (NSString *) directory
                              file: (NSString *) file
{
    [self _setFilename: file];
    if (directory != nil)
        [self setDirectory: directory];
    [self setNameFieldStringValue: file];

    return [self runModal];
}

// Runs the panel as an application-modal window and leaves it on screen when the session ends.
- (NSInteger) _runModalSession {
    NSInteger res;
    if ([[NSDisplay currentDisplay]
                implementsCustomPanelForClass: [self class]]) {
        res = [[NSDisplay currentDisplay] savePanel: self
                               runModalForDirectory: [self directory]
                                               file: [self filename]];
    } else if (DarlingPortalRunModal(self, &res)) {
        // The desktop's file chooser ran it.
    } else {
        [self _panelWillShow];
        // Like macOS, show the panel centered rather than at the (screen-clamped) origin saved in its nib.
        [self center];
        [_nameField selectText: self];
        res = [NSApp runModalForWindow: self];
    }
    return res;
}

- (NSInteger) runModal {
    NSInteger res = [self _runModalSession];

    if ([self isVisible])
        [self close];
    return res;
}

- (NSString *) directory {
    return _directory;
}

- (BOOL) treatsFilePackagesAsDirectories {
    return _treatsFilePackagesAsDirectories;
}

- (NSView *) accessoryView {
    return _accessoryView;
}

- (void) setTitle: (NSString *) title {
    // the title is the one of the window, which is what the window manager shows
    [super setTitle: title];
    title = [title copy];
    [_dialogTitle release];
    _dialogTitle = title;
}

// A new session starts without the result of the previous one, so URL never reports a file the user didn't
// choose this time. The docs don't say; this is the conservative reading.
- (void) _panelWillShow {
    [self _setFilename: @""];
    [[_NSSavePanelNavigation navigationForPanel: self] panelWillShow];
}

// The file browser lists the panel's directory, as documented for
// directoryURL; without one it lists "/".
- (void) _showDirectory {
    [[_NSSavePanelNavigation navigationForPanel: self] directoryDidChange];
}

- (void) setDirectory: (NSString *) directory {
    directory = [directory copy];
    [_directory release];
    _directory = directory;
    [self _showDirectory];
}

- (void) setDirectoryURL: (NSURL *) url {
    [self setDirectory: [url path]];
}

- (NSURL *) directoryURL {
    NSString *dir = [self directory];
    return (dir != nil && [dir length] > 0) ? [NSURL fileURLWithPath: dir] : nil;
}

// The required file type is the only allowed one, and reads as the first allowed one
// (https://developer.apple.com/documentation/appkit/nssavepanel/requiredfiletype).
- (void) setRequiredFileType: (NSString *) type {
    [self setAllowedFileTypes: [type length] > 0 ? [NSArray arrayWithObject: type] : nil];
}

- (NSString *) requiredFileType {
    return [[self allowedFileTypes] firstObject];
}

- (void) setMessage: (NSString *) message; {
    @synchronized(self) {
        if (_message != message) {
            [_message release];
            _message = [message copy];
        }
    }
}

- (NSString *) message; {
    id ret = nil;
    @synchronized(self) {
        ret = [[_message copy] autorelease];
    }
    return ret;
}

- (void) setPrompt: (NSString *) prompt; {
    @synchronized(self) {
        if (_prompt != prompt) {
            [_prompt release];
            _prompt = [prompt copy];
        }
    }
}

- (NSString *) prompt; {
    id ret = nil;
    @synchronized(self) {
        ret = [[_prompt copy] autorelease];
    }
    return ret;
}

- (void) setTreatsFilePackagesAsDirectories: (BOOL) flag {
    _treatsFilePackagesAsDirectories = flag;
    [[_NSSavePanelNavigation navigationForPanel: self] refreshList];
}

- (void) setAccessoryView: (NSView *) view {
    NSView *old = _accessoryView;
    _accessoryView = [view retain];
    // The navigation puts the view into the panel, below the file list.
    [[_NSSavePanelNavigation navigationForPanel: self] accessoryViewDidChangeFrom: old];
    [old release];
}

- (void) setCanCreateDirectories: (BOOL) value {
    _canCreateDirectories = value;
}

- (BOOL) canCreateDirectories {
    return _canCreateDirectories;
}

// File types and content types are two views of the same list; an empty list of file types raises
// (https://developer.apple.com/documentation/appkit/nssavepanel/allowedfiletypes).
- (void) setAllowedFileTypes: (NSArray *) value {
    if (value != nil && [value count] == 0)
        [NSException raise: NSInvalidArgumentException format: @"-[NSSavePanel setAllowedFileTypes:] with no types"];

    [_allowedFileTypes release];
    _allowedFileTypes = [value copy];

    // UniformTypeIdentifiers sits above AppKit, so its types are only available when the application loaded it.
    Class utType = NSClassFromString(@"UTType");
    NSMutableArray *types = [NSMutableArray array];
    for (NSString *type in value) {
        id contentType = isTypeIdentifier(type) ? [utType typeWithIdentifier: type]
                                                : [utType typeWithFilenameExtension: type];
        if (contentType != nil && ![types containsObject: contentType])
            [types addObject: contentType];
    }
    [self _storeAllowedContentTypes: types];
}

// The deprecated methods that take types predate the exception and allow any type for an empty list.
- (void) _setAllowedFileTypesOrAny: (NSArray *) types {
    [self setAllowedFileTypes: [types count] > 0 ? types : nil];
}

- (NSArray *) allowedFileTypes {
    return [[_allowedFileTypes copy] autorelease];
}

- (NSArray *) allowedContentTypes {
    return _allowedContentTypes ? [[_allowedContentTypes copy] autorelease]
                                : [NSArray array];
}

- (void) setAllowedContentTypes: (NSArray *) types {
    NSMutableArray *extensions = [NSMutableArray array];
    for (id type in types) {
        if (![type respondsToSelector: @selector(preferredFilenameExtension)])
            continue;
        NSString *extension = [type preferredFilenameExtension];
        if ([extension isKindOfClass: [NSString class]] &&
            [extension length] > 0 && ![extensions containsObject: extension])
            [extensions addObject: extension];
    }
    [_allowedFileTypes release];
    _allowedFileTypes = [extensions count] > 0 ? [extensions copy] : nil;

    [self _storeAllowedContentTypes: types];
}

- (void) _storeAllowedContentTypes: (NSArray *) types {
    id previous = [[[self currentContentType] retain] autorelease];
    NSArray *copy = [types copy];
    [_allowedContentTypes release];
    _allowedContentTypes = copy;

    // A chosen type that is no longer allowed falls back to the first allowed one.
    if (_currentContentType != nil && ![self _allowsContentType: _currentContentType]) {
        [_currentContentType release];
        _currentContentType = nil;
    }
    [self _updateContentTypeMenu];
    [[_NSSavePanelNavigation navigationForPanel: self] selectionRulesDidChange];
    [self _contentTypeChangedFrom: previous];
}

// A question asked before saving is about the file of the old format; a new format names another file, so the
// question is answered Cancel and the panel stays open. Inference: the docs don't cover a change while the
// question is up.
- (void) _contentTypeChangedFrom: (id) previous {
    id current = [self currentContentType];

    if (_confirmation != nil && current != previous && ![current isEqual: previous])
        [self _dismissConfirmation];
}

static BOOL contentTypeConforms(id type, NSString *identifier) {
    if (![type respondsToSelector: @selector(identifier)])
        return NO;
    if (UTTypeConformsTo((CFStringRef) [type identifier], (CFStringRef) identifier))
        return YES;
    // a dynamic or imported type may only know its conformance itself
    id other = [NSClassFromString(@"UTType") typeWithIdentifier: identifier];
    return other != nil && [type respondsToSelector: @selector(conformsToType:)] &&
           [type conformsToType: other];
}

- (BOOL) _allowsContentType: (id) type {
    for (id allowed in _allowedContentTypes)
        if (UTTypeEqual((CFStringRef) [allowed identifier], (CFStringRef) [type identifier]))
            return YES;
    return NO;
}

- (UTType *) currentContentType {
    if ([_allowedContentTypes count] == 0)
        return nil;
    return [[(_currentContentType ?: [_allowedContentTypes objectAtIndex: 0]) retain] autorelease];
}

// Choosing nil goes back to the first allowed type. Like on macOS, a type that is neither data
// nor a directory cannot be saved and raises.
- (void) setCurrentContentType: (UTType *) type {
    if (type != nil && !contentTypeConforms(type, (NSString *) kUTTypeData) &&
        !contentTypeConforms(type, (NSString *) kUTTypeDirectory))
        [NSException raise: NSInvalidArgumentException
                    format: @"-[NSSavePanel setCurrentContentType:] %@ conforms to neither public.data nor public.directory",
                            [type identifier]];

    id previous = [[[self currentContentType] retain] autorelease];
    NSString *oldExtension = contentTypeExtension(previous);
    UTType *copy = [type copy];
    [_currentContentType release];
    _currentContentType = copy;

    NSString *extension = contentTypeExtension([self currentContentType]);
    NSString *name = [self nameFieldStringValue];
    if (extension != nil && oldExtension != nil &&
        [[name pathExtension] caseInsensitiveCompare: oldExtension] == NSOrderedSame)
        [self setNameFieldStringValue:
                [[name stringByDeletingPathExtension] stringByAppendingPathExtension: extension]];
    [self _selectCurrentContentTypeInMenu];
    [self _contentTypeChangedFrom: previous];
}

- (BOOL) showsContentTypes {
    return _showsContentTypes;
}

- (void) setShowsContentTypes: (BOOL) flag {
    _showsContentTypes = flag;
    [self _updateContentTypeMenu];
}

- (void) setDelegate: (id) delegate {
    [super setDelegate: delegate];
    [self _updateContentTypeMenu];
}

// The format row sits between the file list and the buttons; showing it takes its height from the list.
- (void) _setContentTypeRowVisible: (BOOL) visible {
    const CGFloat height = 26, gap = 8, labelWidth = 70;
    if (_contentTypePopUp == nil) {
        if (!visible)
            return;
        NSScrollView *list = [_outlineView enclosingScrollView];
        NSRect frame = [list frame];
        NSRect row = NSMakeRect(NSMinX(frame), NSMinY(frame) - height, labelWidth, height);
        _contentTypeLabel = [[NSTextField alloc] initWithFrame: row];
        [_contentTypeLabel setStringValue: NSLocalizedStringFromTableInBundle(
                                   @"File Format:", nil,
                                   [NSBundle bundleForClass: [NSSavePanel class]],
                                   @"The label of the save panel's format menu")];
        [_contentTypeLabel setEditable: NO];
        [_contentTypeLabel setSelectable: NO];
        [_contentTypeLabel setBezeled: NO];
        [_contentTypeLabel setDrawsBackground: NO];
        [_contentTypeLabel setAutoresizingMask: NSViewMaxYMargin];

        row.origin.x += labelWidth;
        row.size.width = NSWidth(frame) - labelWidth;
        _contentTypePopUp = [[NSPopUpButton alloc] initWithFrame: row pullsDown: NO];
        [_contentTypePopUp setAutoresizingMask: NSViewWidthSizable | NSViewMaxYMargin];
        [_contentTypePopUp setTarget: self];
        [_contentTypePopUp setAction: @selector(_contentTypeChosen:)];
        [_contentTypePopUp setHidden: YES];
        [_contentTypeLabel setHidden: YES];
        [[list superview] addSubview: _contentTypeLabel];
        [[list superview] addSubview: _contentTypePopUp];
    }
    if (visible == ![_contentTypePopUp isHidden])
        return;

    NSScrollView *list = [_outlineView enclosingScrollView];
    NSRect frame = [list frame];
    CGFloat delta = visible ? height + gap : -(height + gap);
    frame.origin.y += delta;
    frame.size.height -= delta;
    [list setFrame: frame];
    NSRect row = [_contentTypePopUp frame];
    row.origin.y = NSMinY(frame) - gap - height;
    [_contentTypePopUp setFrameOrigin: row.origin];
    [_contentTypeLabel setFrameOrigin: NSMakePoint(NSMinX([_contentTypeLabel frame]), row.origin.y)];
    [_contentTypePopUp setHidden: !visible];
    [_contentTypeLabel setHidden: !visible];
}

// The format menu lists the allowed content types under the delegate's names, or their descriptions.
// An open panel has no name field and shows no format menu.
- (void) _updateContentTypeMenu {
    NSArray *types = [self allowedContentTypes];
    BOOL visible = _showsContentTypes && _nameField != nil && [types count] > 0;
    [self _setContentTypeRowVisible: visible];
    if (_contentTypePopUp == nil)
        return;
    if (!visible) {
        [_contentTypePopUp removeAllItems];
        return;
    }

    id delegate = [self delegate];
    NSMutableArray *titles = [NSMutableArray array];
    for (id type in types) {
        NSString *title = nil;
        if ([delegate respondsToSelector: @selector(panel:displayNameForType:)])
            title = [delegate panel: self displayNameForType: type];
        if ([title length] == 0 && [type respondsToSelector: @selector(localizedDescription)])
            title = [type localizedDescription];
        if ([title length] == 0)
            title = [type identifier];
        [titles addObject: title];
    }
    // naming a type may have changed the panel, which then already rebuilt the menu
    if (!_showsContentTypes || delegate != [self delegate] ||
        ![types isEqualToArray: [self allowedContentTypes]])
        return;

    // items are built directly: a popup button merges items of equal titles
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
    [menu setAutoenablesItems: NO];
    for (NSUInteger i = 0; i < [types count]; i++) {
        NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: [titles objectAtIndex: i]
                                                       action: NULL
                                                keyEquivalent: @""] autorelease];
        [item setRepresentedObject: [types objectAtIndex: i]];
        [menu addItem: item];
    }
    [_contentTypePopUp setMenu: menu];
    [self _selectCurrentContentTypeInMenu];
}

- (void) _selectCurrentContentTypeInMenu {
    NSString *identifier = [[self currentContentType] identifier];
    for (NSMenuItem *item in [_contentTypePopUp itemArray]) {
        if (identifier != nil && UTTypeEqual((CFStringRef) [[item representedObject] identifier],
                                             (CFStringRef) identifier)) {
            [_contentTypePopUp selectItem: item];
            return;
        }
    }
}

- (void) _contentTypeChosen: (NSPopUpButton *) sender {
    [self setCurrentContentType: [[sender selectedItem] representedObject]];
}

- (void) setAllowsOtherFileTypes: (BOOL) value {
    _allowsOtherFileTypes = value;
}

- (BOOL) allowsOtherFileTypes {
    return _allowsOtherFileTypes;
}

// Runs the panel as a sheet of the window on the main thread, reporting to the delegate's
// legacy -panelDidEnd:returnCode:contextInfo: method.
// Sends the didEndSelector of the deprecated sheet methods. Their return code was once an int; the full
// response is passed, which a callback declaring an int still reads correctly.
- (void) _sendLegacyDidEnd: (NSModalResponse) response
                toDelegate: (id) modalDelegate
            didEndSelector: (SEL) didEndSelector
               contextInfo: (void *) contextInfo
{
    if (modalDelegate == nil || didEndSelector == NULL)
        return;

    NSInvocation *inv = [NSInvocation
            invocationWithMethodSignature:
                    [self methodSignatureForSelector: @selector
                            (_selector_savePanelDidEnd:returnCode:contextInfo:)]];
    NSSavePanel *panel = self;
    NSModalResponse code = response;
    [inv setTarget: modalDelegate];
    [inv setSelector: didEndSelector];
    [inv setArgument: &panel atIndex: 2];
    [inv setArgument: &code atIndex: 3];
    [inv setArgument: &contextInfo atIndex: 4];
    [inv invoke];
}

- (void) _beginLegacySheetForWindow: (NSWindow *) window
                      modalDelegate: (id) modalDelegate
                     didEndSelector: (SEL) didEndSelector
                        contextInfo: (void *) contextInfo
{
    [self beginSheetModalForWindow: window
                 completionHandler: ^(NSModalResponse response) {
        [self _sendLegacyDidEnd: response
                     toDelegate: modalDelegate
                 didEndSelector: didEndSelector
                    contextInfo: contextInfo];
    }];
}

// Without a window the panel runs as a standalone modal window; the delegate learns the result
// after the modal session ends and before the panel is dismissed.
- (void) _runLegacyModalForDelegate: (id) modalDelegate
                     didEndSelector: (SEL) didEndSelector
                        contextInfo: (void *) contextInfo
{
    NSModalResponse response = [self _runModalSession];

    [self _sendLegacyDidEnd: response
                 toDelegate: modalDelegate
             didEndSelector: didEndSelector
                contextInfo: contextInfo];
    [self orderOut: nil];
}

- (void) beginSheetForDirectory: (NSString *) path
                           file: (NSString *) name
                 modalForWindow: (NSWindow *) docWindow
                  modalDelegate: (id) modalDelegate
                 didEndSelector: (SEL) didEndSelector
                    contextInfo: (void *) contextInfo
{
    [self _setFilename: name];
    if (path != nil)
        [self setDirectory: path];
    [self setNameFieldStringValue: name];

    // A window gets a real sheet; AppKit must not run the panel off the main thread.
    if (docWindow != nil)
        [self _beginLegacySheetForWindow: docWindow
                           modalDelegate: modalDelegate
                          didEndSelector: didEndSelector
                             contextInfo: contextInfo];
    else
        [self _runLegacyModalForDelegate: modalDelegate didEndSelector: didEndSelector contextInfo: contextInfo];
}

- (void) _selector_savePanelDidEnd: (NSSavePanel *) sheet
                        returnCode: (NSModalResponse) returnCode
                       contextInfo: (void *) contextInfo;
{
}

@end

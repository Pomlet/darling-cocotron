#import "_NSFileSystemDataSource.h"
#include <stdlib.h>
#import <AppKit/NSOutlineView.h>
#import <AppKit/NSTableColumn.h>
#import <AppKit/NSWorkspace.h>

@implementation _NSFileSystemDataSource

@synthesize showsHiddenFiles = _showsHiddenFiles;
@synthesize treatsPackagesAsDirectories = _treatsPackagesAsDirectories;
@synthesize enabledBlock = _enabledBlock;

- (id) init {
    self = [super init];
    _fileManager = [[NSFileManager defaultManager] retain];
    _urls = [[NSMutableDictionary alloc] init];
    _children = [[NSMutableDictionary alloc] init];
    _directories = [[NSMutableSet alloc] init];
    _enabled = [[NSMutableSet alloc] init];
    return self;
}

- (void) dealloc {
    [_fileManager release];
    [_rootURL release];
    [_urls release];
    [_children release];
    [_directories release];
    [_enabled release];
    [_enabledBlock release];
    [super dealloc];
}

- (void) setRootURL: (NSURL *) url {
    if (![[url path] isEqual: [_rootURL path]])
        [_urls removeAllObjects];
    url = [url retain];
    [_rootURL release];
    _rootURL = url;
}

- (NSURL *) rootURL {
    if (_rootURL != nil)
        return _rootURL;
    return [NSURL fileURLWithPath: @"/" isDirectory: YES];
}

// Reads one folder and records its entries.
- (NSArray *) _listDirectory: (NSURL *) directory {
    NSArray *urls = [_fileManager contentsOfDirectoryAtURL: directory
                                includingPropertiesForKeys: nil
                                                   options: 0
                                                     error: nil];
    // A folder can have tens of thousands of entries, so the work per entry must not leave
    // temporary strings behind (they would all stay alive until the run loop's pool drains):
    // each name is made once, the sort compares those names, and the loops drain their own pools.
    NSUInteger count = [urls count];
    NSMutableArray *names = [NSMutableArray arrayWithCapacity: count];
    NSUInteger *order = malloc(sizeof(NSUInteger) * (count + 1));
    NSUInteger shown = 0;
    for (NSUInteger i = 0; i < count; i++) {
        @autoreleasepool {
            NSString *name = [[urls objectAtIndex: i] lastPathComponent];
            if (!_showsHiddenFiles && [name hasPrefix: @"."])
                continue;
            [names addObject: name];
            order[shown++] = i;
        }
    }
    // order holds URL indexes while names holds the shown names in the same sequence; sort by
    // position in names, then translate to URL indexes
    NSUInteger *position = malloc(sizeof(NSUInteger) * (shown + 1));
    for (NSUInteger i = 0; i < shown; i++)
        position[i] = i;
    qsort_b(position, shown, sizeof(NSUInteger), ^int(const void *a, const void *b) {
        return (int) [[names objectAtIndex: *(const NSUInteger *) a]
                localizedStandardCompare: [names objectAtIndex: *(const NSUInteger *) b]];
    });

    NSMutableArray *entries = [NSMutableArray arrayWithCapacity: shown];
    for (NSUInteger i = 0; i < shown; i++) {
        @autoreleasepool {
            NSURL *url = [urls objectAtIndex: order[position[i]]];
            NSString *path = [url path];
            NSURL *known = [_urls objectForKey: path];
            if (known != nil)
                url = known;
            else
                [_urls setObject: url forKey: path];

            BOOL isDirectory = NO;
            [_fileManager fileExistsAtPath: path isDirectory: &isDirectory];
            [entries addObject: url];
            if (isDirectory)
                [_directories addObject: path];
            if (_enabledBlock == nil || _enabledBlock(url, isDirectory))
                [_enabled addObject: path];
        }
    }
    free(position);
    free(order);

    [_children setObject: entries forKey: [directory path]];
    return entries;
}

- (NSArray *) _entriesOfDirectory: (NSURL *) directory {
    NSArray *entries = [_children objectForKey: [directory path]];
    return entries != nil ? entries : [self _listDirectory: directory];
}

- (void) reload {
    [_children removeAllObjects];
    [_directories removeAllObjects];
    [_enabled removeAllObjects];
    [self _listDirectory: [self rootURL]];
}

// The listed entries stay; only which of them can be chosen is asked again.
- (void) revalidate {
    [_enabled removeAllObjects];
    for (NSArray *entries in [_children objectEnumerator]) {
        for (NSURL *url in entries) {
            BOOL isDirectory = [_directories containsObject: [url path]];

            if (_enabledBlock == nil || _enabledBlock(url, isDirectory))
                [_enabled addObject: [url path]];
        }
    }
}

- (NSArray *) entries {
    NSArray *entries = [_children objectForKey: [[self rootURL] path]];
    return entries != nil ? entries : [NSArray array];
}

- (BOOL) isDirectoryEntry: (NSURL *) url {
    return url != nil && [_directories containsObject: [url path]];
}

- (BOOL) isEnabledEntry: (NSURL *) url {
    return url != nil && [_enabled containsObject: [url path]];
}

- (BOOL) isExpandableEntry: (NSURL *) url {
    return [self isDirectoryEntry: url] &&
           (_treatsPackagesAsDirectories || ![[NSWorkspace sharedWorkspace] isFilePackageAtPath: [url path]]);
}

- (NSInteger) outlineView: (NSOutlineView *) outlineView
        numberOfChildrenOfItem: (NSURL *) url
{
    if (url == nil)
        return [[self entries] count];
    return [self isExpandableEntry: url] ? [[self _entriesOfDirectory: url] count] : 0;
}

- (BOOL) outlineView: (NSOutlineView *) outlineView
        isItemExpandable: (NSURL *) url
{
    return [self isExpandableEntry: url];
}

- (NSURL *) outlineView: (NSOutlineView *) outlineView
                  child: (NSInteger) index
                 ofItem: (NSURL *) url
{
    return [(url == nil ? [self entries] : [self _entriesOfDirectory: url]) objectAtIndex: index];
}

- (NSString *) outlineView: (NSOutlineView *) outlineView
        objectValueForTableColumn: (NSTableColumn *) tableColumn
                           byItem: (NSURL *) url
{
    if ([[tableColumn identifier] isEqual: @"kind"]) {
        NSBundle *bundle = [NSBundle bundleForClass: [self class]];
        if ([self isDirectoryEntry: url]) {
            if ([[[url pathExtension] lowercaseString] isEqual: @"app"])
                return NSLocalizedStringFromTableInBundle(
                        @"Application", nil, bundle,
                        @"The kind of an application in a file panel");
            return NSLocalizedStringFromTableInBundle(
                    @"Folder", nil, bundle, @"The kind of a folder in a file panel");
        }
        return NSLocalizedStringFromTableInBundle(
                @"Document", nil, bundle, @"The kind of a file in a file panel");
    }
    return [url lastPathComponent];
}

@end

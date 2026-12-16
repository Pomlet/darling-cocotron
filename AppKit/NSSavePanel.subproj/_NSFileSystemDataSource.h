#import <Foundation/Foundation.h>

// The folders shown by the open and save panels as an outline: the listed folder's
// entries sorted by name, and inside each expandable folder its own entries. A folder
// is expandable unless it is a package and packages are not treated as folders. Which
// entries are enabled is decided by a block.
@interface _NSFileSystemDataSource : NSObject {
    NSFileManager *_fileManager;
    NSURL *_rootURL;
    // The outline keeps expansion per item, so each path keeps one URL object across reloads.
    NSMutableDictionary *_urls;
    NSMutableDictionary *_children;
    NSMutableSet *_directories;
    NSMutableSet *_enabled;
    BOOL _showsHiddenFiles;
    BOOL _treatsPackagesAsDirectories;
    BOOL (^_enabledBlock)(NSURL *url, BOOL isDirectory);
}

// The folder listed; nil lists "/".
- (void) setRootURL: (NSURL *) url;
- (NSURL *) rootURL;

@property(nonatomic) BOOL showsHiddenFiles;
@property(nonatomic) BOOL treatsPackagesAsDirectories;
// Called for every entry when its folder is read, to learn whether the user can select it.
@property(nonatomic, copy) BOOL (^enabledBlock)(NSURL *url, BOOL isDirectory);

// Reads the folders again, keeping the URL objects of entries that are still there.
- (void) reload;
- (void) revalidate;
// The listed folder's own entries.
- (NSArray *) entries;
- (BOOL) isDirectoryEntry: (NSURL *) url;
- (BOOL) isEnabledEntry: (NSURL *) url;
- (BOOL) isExpandableEntry: (NSURL *) url;

@end

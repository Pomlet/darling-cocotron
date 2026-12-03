#import <Foundation/Foundation.h>

typedef NS_OPTIONS(NSUInteger, NSMediaLibrary) {
    NSMediaLibraryAudio = 1UL << 0,
    NSMediaLibraryImage = 1UL << 1,
    NSMediaLibraryMovie = 1UL << 2
};

@interface NSMediaLibraryBrowserController : NSObject
@property (class, readonly, strong) NSMediaLibraryBrowserController *sharedMediaLibraryBrowserController;
@property (getter=isVisible) BOOL visible;
@property NSRect frame;
@property NSMediaLibrary mediaLibraries;
- (void) togglePanel: (id) sender;
@end

// The host has no media libraries to browse, so the shared browser keeps the
// state apps set and shows no panel.
@implementation NSMediaLibraryBrowserController

+ (NSMediaLibraryBrowserController *) sharedMediaLibraryBrowserController {
    static NSMediaLibraryBrowserController *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [[self alloc] init];
    });
    return shared;
}

- (void) togglePanel: (id) sender {
    self.visible = !self.visible;
}

@end

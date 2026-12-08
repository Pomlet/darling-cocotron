// Link with candidate AppKit; no windows are needed.
// https://developer.apple.com/documentation/appkit/nsdocumentcontroller/openuntitleddocumentanddisplay(_:)
// https://developer.apple.com/documentation/appkit/nsdocumentcontroller/opendocument(withcontentsof:display:completionhandler:)
// Opening a document records it with addDocument:, but sends it makeWindowControllers and showWindows only when asked
// to display it, so a caller that passes NO can give the document its own window controllers.
#import <AppKit/NSDocument.h>
#import <AppKit/NSDocumentController.h>
#include <stdlib.h>

@interface DisplayController : NSDocumentController
- (void)setTypes:(NSArray *)types;
@end
@implementation DisplayController
- (void)setTypes:(NSArray *)types {
    [_fileTypes release];
    _fileTypes = [types copy];
}
@end

static int made, shown;

@interface CountingDocument : NSDocument
@end
@implementation CountingDocument
- (void)makeWindowControllers { made++; }
- (void)showWindows { shown++; }
- (BOOL)readFromData:(NSData *)data ofType:(NSString *)type error:(NSError **)error { return YES; }
@end

static void expect(BOOL condition, NSString *message) {
    if (!condition) { NSLog(@"FAIL: %@", message); exit(1); }
}

int main(void) {
    @autoreleasepool {
        DisplayController *controller = [DisplayController new];
        [controller setTypes:@[ @{@"CFBundleTypeName": @"Counting", @"CFBundleTypeRole": @"Editor",
                                  @"CFBundleTypeExtensions": @[ @"counting" ], @"NSDocumentClass": @"CountingDocument"} ]];

        NSDocument *hidden = [controller openUntitledDocumentAndDisplay:NO error:NULL];
        expect(hidden != nil && [[controller documents] containsObject:hidden], @"an undisplayed untitled document is not recorded");
        expect(made == 0 && shown == 0, @"an undisplayed untitled document got window controllers or was shown");

        NSDocument *shownDocument = [controller openUntitledDocumentAndDisplay:YES error:NULL];
        expect(shownDocument != nil && made == 1 && shown == 1, @"a displayed untitled document did not get window controllers and show them");

        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"display-test.counting"];
        expect([[NSData data] writeToFile:path atomically:NO], @"cannot write the test file");
        NSURL *url = [NSURL fileURLWithPath:path];

        NSDocument *opened = [controller openDocumentWithContentsOfURL:url display:NO error:NULL];
        expect(opened != nil && [[controller documents] containsObject:opened], @"an undisplayed file document is not recorded");
        expect(made == 1 && shown == 1, @"an undisplayed file document got window controllers or was shown");

        // Displaying a document that is already open only shows its windows.
        expect([controller openDocumentWithContentsOfURL:url display:YES error:NULL] == opened, @"reopening made a second document");
        expect(made == 1 && shown == 2, @"displaying an open document made window controllers again or did not show it");

        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    }
    NSLog(@"PASS");
    return 0;
}

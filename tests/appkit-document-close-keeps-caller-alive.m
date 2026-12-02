// SPDX-License-Identifier: MIT
// Pomlet. Needs a window server. No ARC.
// A document owned only by the document controller and closed from its window's -performClose: is still
// alive when its -canCloseDocumentWithDelegate:shouldCloseSelector:contextInfo: override returns from
// super, as Microsoft Word's override uses it then; it is freed once the autorelease pool drains.
#import <AppKit/AppKit.h>
#include <stdio.h>

static BOOL deallocated, deallocatedInsideClose, superReturned;

@interface Doc : NSDocument
@end

@implementation Doc
- (void) makeWindowControllers {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 150)
                                                   styleMask: NSTitledWindowMask | NSClosableWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    NSWindowController *controller = [[NSWindowController alloc] initWithWindow: window];

    [window release];
    [self addWindowController: controller];
    [controller release];
}
- (void) canCloseDocumentWithDelegate: (id) delegate shouldCloseSelector: (SEL) selector
                          contextInfo: (void *) info {
    [super canCloseDocumentWithDelegate: delegate shouldCloseSelector: selector contextInfo: info];
    superReturned = YES;
    deallocatedInsideClose = deallocated;
}
- (void) dealloc {
    deallocated = YES;
    [super dealloc];
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    NSAutoreleasePool *outer = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    Doc *document = [[Doc alloc] initWithType: @"public.plain-text" error: NULL];
    [document makeWindowControllers];
    [[NSDocumentController sharedDocumentController] addDocument: document];
    NSWindow *window = [[[document windowControllers] objectAtIndex: 0] window];
    [window orderFront: nil];
    [document release];
    [window performClose: nil];
    BOOL closed = superReturned && [[[NSDocumentController sharedDocumentController] documents] count] == 0;
    [pool drain];

    int failures = 0;
    BOOL alive = closed && !deallocatedInsideClose;
    printf("%s: the document outlives its close until its override returns\n", alive ? "PASS" : "FAIL");
    failures += !alive;
    printf("%s: the closed document is freed with the autorelease pool\n", deallocated ? "PASS" : "FAIL");
    failures += !deallocated;
    [outer drain];
    return failures ? 1 : 0;
}

// Copyright (C) 2026 Lubos Dolezel
//
// A window loaded from a nib is created with -initWithContentRect:styleMask:backing:defer:, then gets the
// attributes the nib stores. A nib window without a toolbar has no toolbar to apply, so a toolbar that the
// window class installs in its initializer stays. A nib window that does archive a toolbar gets that one.
//
// Build: clang -framework AppKit appkit-window-template-keeps-init-toolbar.m
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface InitToolbarWindow : NSWindow
@end

@implementation InitToolbarWindow
- (instancetype)initWithContentRect:(NSRect)rect styleMask:(NSWindowStyleMask)style
                            backing:(NSBackingStoreType)backing defer:(BOOL)defer {
    self = [super initWithContentRect:rect styleMask:style backing:backing defer:defer];

    NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier:@"init"] autorelease];
    [self setToolbar:toolbar];
    return self;
}
@end

static void setIvar(id object, const char *name, const void *value, size_t size) {
    Ivar ivar = class_getInstanceVariable([object class], name);
    if (ivar == NULL) {
        fprintf(stderr, "no ivar %s\n", name);
        exit(2);
    }
    memcpy((char *)object + ivar_getOffset(ivar), value, size);
}

// A window template as the nib decoder leaves it, before it turns into its window.
static id windowTemplate(NSString *windowClass, NSToolbar *archivedToolbar) {
    id template = [[NSClassFromString(@"NSWindowTemplate") alloc] init];
    NSRect rect = NSMakeRect(100, 100, 400, 300);
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskResizable;
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    NSString *className = [windowClass copy];

    setIvar(template, "_windowClass", &className, sizeof className);
    setIvar(template, "windowRect", &rect, sizeof rect);
    setIvar(template, "_windowStyleMask", &style, sizeof style);
    setIvar(template, "windowView", &view, sizeof view);

    if (archivedToolbar != nil) {
        [archivedToolbar retain];
        setIvar(template, "_viewClass", &archivedToolbar, sizeof archivedToolbar);
    }
    return template;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *window = [windowTemplate(@"InitToolbarWindow", nil) awakeAfterUsingCoder:nil];
        CHECK([window isKindOfClass:[InitToolbarWindow class]]);
        CHECK([[[window toolbar] identifier] isEqualToString:@"init"]);
        fprintf(stderr, "no archived toolbar: %s\n", [[[window toolbar] identifier] UTF8String] ?: "(none)");

        NSToolbar *archived = [[[NSToolbar alloc] initWithIdentifier:@"nib"] autorelease];
        window = [windowTemplate(@"InitToolbarWindow", archived) awakeAfterUsingCoder:nil];
        CHECK([window toolbar] == archived);

        window = [windowTemplate(@"NSWindow", nil) awakeAfterUsingCoder:nil];
        CHECK([window toolbar] == nil);

        window = [windowTemplate(@"NSWindow", archived) awakeAfterUsingCoder:nil];
        CHECK([window toolbar] == archived);
    }
    if (failures) {
        printf("%d FAILED\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}

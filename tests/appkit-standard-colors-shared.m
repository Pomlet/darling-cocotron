// Copyright (C) 2026 Lubos Dolezel
// The standard colors are shared instances that survive an unbalanced release, which applications
// such as Microsoft Word depend on (see the QUIRK at NSColor_CGColorShared).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

int main(void)
{
    SEL selectors[] = {
        @selector(clearColor), @selector(blackColor), @selector(blueColor), @selector(brownColor),
        @selector(cyanColor), @selector(darkGrayColor), @selector(grayColor), @selector(greenColor),
        @selector(lightGrayColor), @selector(magentaColor), @selector(orangeColor), @selector(purpleColor),
        @selector(redColor), @selector(whiteColor), @selector(yellowColor),
    };

    for (size_t i = 0; i < sizeof(selectors) / sizeof(selectors[0]); i++) {
        NSColor *first;
        @autoreleasepool {
            first = [NSColor performSelector: selectors[i]];
            // The unbalanced release an application may make.
            [first release];
        }
        @autoreleasepool {
            NSColor *second = [NSColor performSelector: selectors[i]];
            CHECK(second == first);
            CHECK([second isEqual: [[second copy] autorelease]]);
            CHECK([second CGColor] != NULL);
        }
    }

    // Colors made from components are ordinary objects.
    @autoreleasepool {
        NSColor *made = [NSColor colorWithSRGBRed: 0.5 green: 0.5 blue: 0.5 alpha: 1];
        CHECK([made retainCount] < 1000);
    }

    CHECK([[NSColor grayColor] whiteComponent] == 0.5);
    CHECK([[NSColor redColor] redComponent] == 1.0);

    if (g_failures == 0)
        printf("PASS\n");
    return g_failures != 0;
}

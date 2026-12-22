// -[NSRunningApplication executableArchitecture] reports the architecture the current application
// runs as. Applications read it at launch. Needs no display. Prints PASS on success.
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSRunningApplication *current = [NSRunningApplication currentApplication];
        if (![current respondsToSelector: @selector(executableArchitecture)]) {
            printf("FAIL: NSRunningApplication does not answer executableArchitecture\n");
            return 1;
        }
#ifdef __i386__
        NSInteger expected = NSBundleExecutableArchitectureI386;
#else
        NSInteger expected = NSBundleExecutableArchitectureX86_64;
#endif
        if ([current executableArchitecture] != expected) {
            printf("FAIL: executableArchitecture is 0x%lx, expected 0x%lx\n",
                   (long) [current executableArchitecture], (long) expected);
            return 1;
        }
        printf("PASS\n");
        return 0;
    }
}

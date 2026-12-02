// -[NSWorkspace getFileSystemInfoForPath:...] reads the NSURL volume
// resource keys of Foundation. The root volume and a directory on it answer YES with a
// volume type, writability matches access(2) and the answers agree with the keys read
// directly; a missing path answers NO. Built without ARC; also builds on macOS.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void fail(const char *what, const char *path)
{
    printf("FAIL %s: %s\n", path, what);
    failures++;
}

static void checkVolume(NSString *path)
{
    const char *name = [path fileSystemRepresentation];
    NSError *error = nil;
    NSDictionary *values = [[NSURL fileURLWithPath:path]
        resourceValuesForKeys:@[NSURLVolumeURLKey, NSURLVolumeIsRemovableKey, NSURLVolumeIsReadOnlyKey,
                                NSURLVolumeTypeNameKey]
                        error:&error];
    if (values[NSURLVolumeURLKey] == nil)
        fail("NSURLVolumeURLKey is nil", name);
    if (values[NSURLVolumeIsReadOnlyKey] == nil)
        fail("NSURLVolumeIsReadOnlyKey is nil", name);
    if ([values[NSURLVolumeTypeNameKey] length] == 0)
        fail("NSURLVolumeTypeNameKey is empty", name);

    BOOL removable = YES, writable = NO, unmountable = YES;
    NSString *description = nil, *type = nil;
    BOOL result = [[NSWorkspace sharedWorkspace] getFileSystemInfoForPath:path isRemovable:&removable
                                                               isWritable:&writable isUnmountable:&unmountable
                                                              description:&description type:&type];
    printf("%s: %d removable %d writable %d unmountable %d type %s\n", name, result, removable, writable,
           unmountable, [type ?: @"nil" UTF8String]);

    if (!result)
        fail("getFileSystemInfoForPath: returned NO", name);
    if ([type length] == 0)
        fail("no type", name);
    if (![type isEqual:values[NSURLVolumeTypeNameKey]])
        fail("type differs from NSURLVolumeTypeNameKey", name);
    if (removable != [values[NSURLVolumeIsRemovableKey] boolValue])
        fail("removable differs from NSURLVolumeIsRemovableKey", name);
    if (writable == [values[NSURLVolumeIsReadOnlyKey] boolValue])
        fail("writable agrees with NSURLVolumeIsReadOnlyKey", name);
}

int main(void)
{
    @autoreleasepool
    {
        checkVolume(@"/");
        checkVolume(NSTemporaryDirectory());

        NSString *temporary = NSTemporaryDirectory();
        BOOL writable = NO;
        [[NSWorkspace sharedWorkspace] getFileSystemInfoForPath:temporary isRemovable:NULL isWritable:&writable
                                                  isUnmountable:NULL description:NULL type:NULL];
        if (writable != (access([temporary fileSystemRepresentation], W_OK) == 0))
            fail("writable differs from access(W_OK)", [temporary fileSystemRepresentation]);

        if ([[NSWorkspace sharedWorkspace] getFileSystemInfoForPath:@"/nonexistent-pomlet-volume-path"
                                                        isRemovable:NULL isWritable:NULL isUnmountable:NULL
                                                        description:NULL type:NULL])
            fail("a missing path returned YES", "/nonexistent-pomlet-volume-path");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}

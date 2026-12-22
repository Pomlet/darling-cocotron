#import <Foundation/NSObjCRuntime.h>

// macOS 26: how strongly a control applies the tint color.
typedef NS_ENUM(NSInteger, NSTintProminence) {
    NSTintProminenceAutomatic = 0,
    NSTintProminenceNone = 1,
    NSTintProminencePrimary = 2,
    NSTintProminenceSecondary = 3,
};

/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#import <AppKit/NSAnimatorProxy.h>
#import <AppKit/NSLayoutConstraint.h>
#import <Foundation/NSDictionary.h>
#import <objc/runtime.h>

// NSLayoutConstraint comes from CoreAutoLayout; AppKit makes it an animatable property container, as
// macOS does.
static char animationsKey;

@implementation NSLayoutConstraint (NSAnimation)

+ defaultAnimationForKey: (NSString *) key {
    return nil;
}

- (instancetype) animator {
    return [NSAnimatorProxy animatorProxyForTarget: self];
}

- (NSDictionary *) animations {
    return objc_getAssociatedObject(self, &animationsKey);
}

- animationForKey: (NSString *) key {
    return [[self animations] objectForKey: key];
}

- (void) setAnimations: (NSDictionary *) dictionary {
    objc_setAssociatedObject(self, &animationsKey, dictionary, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

@end

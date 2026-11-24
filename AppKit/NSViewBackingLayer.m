#import <AppKit/NSViewBackingLayer.h>

@implementation NSViewBackingLayer

- (void) setBorderColor: (CGColorRef) color {
}

- (void) setBorderWidth: (CGFloat) width {
}

- (void) setMask: (CALayer *) mask {
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

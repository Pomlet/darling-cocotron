#import <Foundation/NSString.h>
#import <QuartzCore/CAValueFunction.h>

NSString *const kCAValueFunctionTranslate = @"translate";
NSString *const kCAValueFunctionTranslateX = @"translateX";
NSString *const kCAValueFunctionTranslateY = @"translateY";
NSString *const kCAValueFunctionTranslateZ = @"translateZ";

NSString *const kCAValueFunctionScale = @"scale";
NSString *const kCAValueFunctionScaleX = @"scaleX";
NSString *const kCAValueFunctionScaleY = @"scaleY";
NSString *const kCAValueFunctionScaleZ = @"scaleZ";

NSString *const kCAValueFunctionRotateX = @"rotateX";
NSString *const kCAValueFunctionRotateY = @"rotateY";
NSString *const kCAValueFunctionRotateZ = @"rotateZ";

@implementation CAValueFunction

- initWithName: (NSString *) name {
    NS_EXTRA(CAValueFunction, self)->_name = [name copy];
    return self;
}

- (void) dealloc {
    [NS_EXTRA(CAValueFunction, self)->_name release];
    NS_EXTRA_FREE(CAValueFunction, self);
    [super dealloc];
}

+ functionWithName: (NSString *) name {
    return [[[self alloc] initWithName: name] autorelease];
}

- (NSString *) name {
    return NS_EXTRA(CAValueFunction, self)->_name;
}

@end

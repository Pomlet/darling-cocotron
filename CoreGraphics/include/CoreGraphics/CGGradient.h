#ifndef CGGRADIENT_H
#define CGGRADIENT_H

#import <CoreGraphics/CGColorSpace.h>
#import <CoreGraphics/CGGeometry.h>
#import <CoreGraphics/CoreGraphicsExport.h>

CF_IMPLICIT_BRIDGING_ENABLED

typedef struct CGGradient *CGGradientRef;

typedef CF_OPTIONS(uint32_t, CGGradientDrawingOptions)
{
    kCGGradientDrawsBeforeStartLocation = 0x01,
    kCGGradientDrawsAfterEndLocation = 0x02
};

CGGradientRef CGGradientCreateWithColorComponents(CGColorSpaceRef colorSpace,
                                                  const CGFloat components[],
                                                  const CGFloat locations[],
                                                  size_t count);
CGGradientRef _Nullable CGGradientCreateWithColors(CGColorSpaceRef _Nullable colorSpace,
                                         CFArrayRef _Nonnull colors,
                                         const CGFloat *_Nullable locations)
    CF_SWIFT_NAME(CGGradient.init(colorsSpace:colors:locations:));

void CGGradientRelease(CGGradientRef self);
CGGradientRef CGGradientRetain(CGGradientRef self);

COREGRAPHICS_EXPORT CFTypeID CGGradientGetTypeID(void);

CF_IMPLICIT_BRIDGING_DISABLED

#endif /* CGGRADIENT_H */

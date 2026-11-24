#pragma once

#import <Foundation/NSGeometry.h>

@class NSTextField;

typedef struct {
    CGFloat first, last;
} NSTextFieldBaselineOffsets;

#ifdef __cplusplus
extern "C" {
#endif

// Measure a proposed frame size without changing the field or its bounds.
NSTextFieldBaselineOffsets NSTextFieldMeasureBaselinesForSize(NSTextField *field, NSSize size);

#ifdef __cplusplus
}
#endif

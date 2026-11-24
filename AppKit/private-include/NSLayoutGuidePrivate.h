#pragma once

#import <AppKit/NSLayoutGuide.h>

@interface NSLayoutGuide (DarlingGeometry)
- (void)_setOwningView:(NSView *)view;

// Window content guides derive a fixed inset frame from their owning window.
- (BOOL)_darlingUsesFixedLayoutFrame;
@end

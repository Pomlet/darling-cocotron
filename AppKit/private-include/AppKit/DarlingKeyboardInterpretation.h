#import <Foundation/NSObject.h>

@class NSEvent;

// Legacy responders preserve their filtering; input contexts use client callbacks.
__attribute__((visibility("hidden")))
BOOL DarlingInterpretKeyEvent(id client, NSEvent *event, BOOL textInputContextRules);

#pragma once

#import <AppKit/NSView.h>
#import <AppKit/NSViewController.h>

@interface NSViewController (NSViewControllerAppearance)
- (void)_notifyViewAppearance:(SEL)selector;
@end

void NSViewNotifyViewControllerAppearance(NSView *view, SEL selector);

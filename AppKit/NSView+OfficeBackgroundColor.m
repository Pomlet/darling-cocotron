/* Office hack: Office's Open window sends -setBackgroundColor: to a plain layer-backed NSView.
 * Public AppKit documents no such NSView method; this keeps the colour and gives it to the
 * view's layer. Listed in docs/app-specific-hacks.md. */
#import <AppKit/NSView.h>
#import <AppKit/NSColor.h>
#import <QuartzCore/CALayer.h>
#import <objc/runtime.h>

static char OfficeBackgroundColorKey;

@implementation NSView (OfficeBackgroundColor)

- (NSColor *) backgroundColor {
    return objc_getAssociatedObject(self, &OfficeBackgroundColorKey);
}

- (void) setBackgroundColor: (NSColor *) color {
    objc_setAssociatedObject(self, &OfficeBackgroundColorKey, color, OBJC_ASSOCIATION_COPY);
    [[self layer] setBackgroundColor: [color CGColor]];
}

@end

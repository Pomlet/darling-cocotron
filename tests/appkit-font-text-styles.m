// NSFont preferredFontForTextStyle:options: and NSFontDescriptor
// preferredFontDescriptorForTextStyle:options: give the system font at the
// size and weight of each macOS text style in Apple's Human Interface
// Guidelines typography table.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void check_style(NSFontTextStyle style, CGFloat size, BOOL bold) {
    NSFont *font = [NSFont preferredFontForTextStyle: style options: @{}];
    BOOL isBold = ([[NSFontManager sharedFontManager] traitsOfFont: font] & NSBoldFontMask) != 0;
    if (font == nil || [font pointSize] != size || isBold != bold) {
        fprintf(stderr, "FAIL %s: %g bold=%d, expected %g bold=%d\n", [style UTF8String],
                [font pointSize], isBold, size, bold);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        check_style(NSFontTextStyleLargeTitle, 26, NO);
        check_style(NSFontTextStyleTitle1, 22, NO);
        check_style(NSFontTextStyleTitle2, 17, NO);
        check_style(NSFontTextStyleTitle3, 15, NO);
        check_style(NSFontTextStyleHeadline, 13, YES);
        check_style(NSFontTextStyleSubheadline, 11, NO);
        check_style(NSFontTextStyleBody, 13, NO);
        check_style(NSFontTextStyleCallout, 12, NO);
        check_style(NSFontTextStyleFootnote, 10, NO);
        check_style(NSFontTextStyleCaption1, 10, NO);
        check_style(NSFontTextStyleCaption2, 10, NO);

        NSFontDescriptor *descriptor = [NSFontDescriptor preferredFontDescriptorForTextStyle: NSFontTextStyleTitle2 options: @{}];
        if ([[NSFont fontWithDescriptor: descriptor size: 0] pointSize] != 17) {
            fprintf(stderr, "FAIL descriptor for title 2\n");
            failures++;
        }
    }
    if (failures == 0)
        printf("NSFont text styles PASS\n");
    return failures != 0;
}

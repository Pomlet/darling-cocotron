/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

// CGDisplayGetDrawingContext: NULL for a display that is not captured; for a captured one, a context
// of the display's pixel size that stays the same while captured; NULL again after the release.
// Needs a display (run on the X server of the guest or a Wayland compositor).
// Exit code 0 is success, otherwise the number of the failed check.
#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

int main(void) {
    CGDirectDisplayID display = CGMainDisplayID();
    if (display == kCGNullDirectDisplay) {
        printf("no display\n");
        return 100;
    }

    CHECK(1, CGDisplayGetDrawingContext(display) == NULL);
    CHECK(2, CGDisplayCapture(display) == kCGErrorSuccess);

    CGContextRef context = CGDisplayGetDrawingContext(display);
    CHECK(3, context != NULL);
    CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display);
    CHECK(4, CGBitmapContextGetWidth(context) == CGDisplayModeGetPixelWidth(mode));
    CHECK(5, CGBitmapContextGetHeight(context) == CGDisplayModeGetPixelHeight(mode));
    CGDisplayModeRelease(mode);
    CHECK(6, CGDisplayGetDrawingContext(display) == context);

    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 10, 10));

    CHECK(7, CGDisplayRelease(display) == kCGErrorSuccess);
    CHECK(8, CGDisplayGetDrawingContext(display) == NULL);
    printf("PASS\n");
    return 0;
}

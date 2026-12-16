// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test: CGColorEqualToColor and CGColorGetAlpha take NULL colors, equal only to NULL and with alpha 0
// (see the QUIRK comment in CoreGraphics/CGColor.m).
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); return 20; } } while (0)

int main(void) {
    CGColorRef black = CGColorCreateGenericRGB(0, 0, 0, 1);
    CGColorRef alsoBlack = CGColorCreateGenericRGB(0, 0, 0, 1);

    CHECK(CGColorEqualToColor(NULL, NULL));
    CHECK(!CGColorEqualToColor(black, NULL));
    CHECK(!CGColorEqualToColor(NULL, black));
    CHECK(CGColorEqualToColor(black, alsoBlack));
    CHECK(CGColorGetAlpha(NULL) == 0);

    CGColorRelease(black);
    CGColorRelease(alsoBlack);
    puts("PASS");
    return 0;
}

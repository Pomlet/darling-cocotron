/* Copyright (C) 2026 Lubos Dolezel */
/* Line and paragraph separators (LF, VT, FF, CR, NEL, U+2028, U+2029) end a
 * line and leave no mark when it is drawn: a line ending in one draws the same
 * pixels as the line without it. Unicode treats them as line-breaking
 * controls, not visible characters (UAX #14 classes BK, CR, LF, NL). */
#include <CoreText/CoreText.h>
#include <stdio.h>
#include <string.h>

enum { WIDTH = 240, HEIGHT = 60 };

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void draw(CTFontRef font, const UniChar *characters, CFIndex length, unsigned char *pixels)
{
    memset(pixels, 0, WIDTH * HEIGHT * 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, WIDTH, HEIGHT, 8, WIDTH * 4, space,
                                                 kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);

    CFStringRef string = CFStringCreateWithCharacters(NULL, characters, length);
    const void *keys[] = {kCTFontAttributeName};
    const void *values[] = {font};
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks,
                                                    &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef text = CFAttributedStringCreate(NULL, string, attributes);
    CTLineRef line = CTLineCreateWithAttributedString(text);

    CGContextSetTextPosition(context, 10, 20);
    CTLineDraw(line, context);

    CFRelease(line);
    CFRelease(text);
    CFRelease(attributes);
    CFRelease(string);
    CGContextRelease(context);
}

int main(void)
{
    static unsigned char expected[WIDTH * HEIGHT * 4], actual[WIDTH * HEIGHT * 4];
    static const UniChar separators[] = {0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029};
    CTFontRef fonts[] = {
        CTFontCreateWithName(CFSTR("Helvetica"), 24, NULL),
        CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 24, NULL),
    };

    for (size_t f = 0; f < sizeof fonts / sizeof *fonts; f++) {
        CHECK(fonts[f] != NULL);
        if (fonts[f] == NULL)
            continue;

        UniChar characters[] = {'T', 'e', 'x', 't', ' ', 0};
        draw(fonts[f], characters, 5, expected);
        int lit = 0;
        for (size_t i = 0; i < sizeof expected; i++)
            lit += expected[i] != 0;
        CHECK(lit > 0);

        for (size_t s = 0; s < sizeof separators / sizeof *separators; s++) {
            characters[5] = separators[s];
            draw(fonts[f], characters, 6, actual);
            if (memcmp(expected, actual, sizeof expected) != 0) {
                fprintf(stderr, "FAIL font %zu: U+%04X drew a mark\n", f, separators[s]);
                failures++;
            }
        }
        CFRelease(fonts[f]);
    }

    printf(failures ? "FAIL (%d)\n" : "CORETEXT LINE SEPARATORS PASS\n", failures);
    return failures != 0;
}

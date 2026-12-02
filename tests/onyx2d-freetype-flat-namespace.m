// Copyright (C) 2026 Lubos Dolezel
// Pomlet guest test: the program exports FreeType functions of its own, as an application
// that bundles FreeType does, and runs with a flat namespace. Onyx2D and CoreText still load fonts
// through Darling's native FreeType and never call the program's.
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

extern char **environ;

static int hijacked;

int FT_Init_FreeType(void **library) { hijacked++; return 1; }
int FT_New_Face(void *library, const char *path, long index, void **face) { hijacked++; return 1; }
int FT_New_Memory_Face(void *library, const void *data, long size, long index, void **face) { hijacked++; return 1; }

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(int argc, char **argv) {
    if (getenv("DYLD_FORCE_FLAT_NAMESPACE") == NULL) {
        setenv("DYLD_FORCE_FLAT_NAMESPACE", "1", 1);
        execve(argv[0], argv, environ);
        perror("execve");
        return 1;
    }

    CGFontRef font = CGFontCreateWithFontName(CFSTR("Helvetica"));
    CHECK(font != NULL && CGFontGetNumberOfGlyphs(font) > 0);

    CTFontRef ctFont = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    UniChar character = 'A';
    CGGlyph glyph = 0;
    CHECK(ctFont != NULL && CTFontGetGlyphsForCharacters(ctFont, &character, &glyph, 1) && glyph != 0);

    CHECK(hijacked == 0);

    if (failures) return 1;
    printf("PASS\n");
    return 0;
}

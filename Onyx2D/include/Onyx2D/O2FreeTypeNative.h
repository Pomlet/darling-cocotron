// Onyx2D and CoreText call Darling's native FreeType wrapper by name. In a process
// that runs with a flat namespace (DYLD_FORCE_FLAT_NAMESPACE), an application that brings its own
// FreeType (Microsoft Office's MetEx.framework exports one) would otherwise take these calls over; its
// FreeType cannot open the host font paths that fontconfig reports, so no font would load.
// Include it after every FreeType header of the file. Test: tests/onyx2d-freetype-flat-namespace.m
#import <dlfcn.h>

static inline void *O2FreeTypeNativeSymbol(const char *name) {
    static void *library;

    if (library == NULL)
        library = dlopen("/usr/lib/native/libFreeType.dylib", RTLD_LAZY | RTLD_LOCAL);

    void *symbol = library != NULL ? dlsym(library, name) : NULL;
    return symbol != NULL ? symbol : dlsym(RTLD_DEFAULT, name);
}

#define O2_FREETYPE_NATIVE(name) ({ \
        static __typeof__(&name) native; \
        if (native == NULL) \
            native = (__typeof__(&name)) O2FreeTypeNativeSymbol(#name); \
        native; \
    })

#define FT_Init_FreeType(...) O2_FREETYPE_NATIVE(FT_Init_FreeType)(__VA_ARGS__)
#define FT_Done_FreeType(...) O2_FREETYPE_NATIVE(FT_Done_FreeType)(__VA_ARGS__)
#define FT_New_Face(...) O2_FREETYPE_NATIVE(FT_New_Face)(__VA_ARGS__)
#define FT_New_Memory_Face(...) O2_FREETYPE_NATIVE(FT_New_Memory_Face)(__VA_ARGS__)
#define FT_Done_Face(...) O2_FREETYPE_NATIVE(FT_Done_Face)(__VA_ARGS__)
#define FT_Load_Glyph(...) O2_FREETYPE_NATIVE(FT_Load_Glyph)(__VA_ARGS__)
#define FT_Get_Advance(...) O2_FREETYPE_NATIVE(FT_Get_Advance)(__VA_ARGS__)
#define FT_Get_Advances(...) O2_FREETYPE_NATIVE(FT_Get_Advances)(__VA_ARGS__)
#define FT_Render_Glyph(...) O2_FREETYPE_NATIVE(FT_Render_Glyph)(__VA_ARGS__)
#define FT_Get_Char_Index(...) O2_FREETYPE_NATIVE(FT_Get_Char_Index)(__VA_ARGS__)
#define FT_Get_First_Char(...) O2_FREETYPE_NATIVE(FT_Get_First_Char)(__VA_ARGS__)
#define FT_Get_Next_Char(...) O2_FREETYPE_NATIVE(FT_Get_Next_Char)(__VA_ARGS__)
#define FT_Get_Name_Index(...) O2_FREETYPE_NATIVE(FT_Get_Name_Index)(__VA_ARGS__)
#define FT_Get_Glyph_Name(...) O2_FREETYPE_NATIVE(FT_Get_Glyph_Name)(__VA_ARGS__)
#define FT_Get_Postscript_Name(...) O2_FREETYPE_NATIVE(FT_Get_Postscript_Name)(__VA_ARGS__)
#define FT_Get_Kerning(...) O2_FREETYPE_NATIVE(FT_Get_Kerning)(__VA_ARGS__)
#define FT_Select_Charmap(...) O2_FREETYPE_NATIVE(FT_Select_Charmap)(__VA_ARGS__)
#define FT_Set_Transform(...) O2_FREETYPE_NATIVE(FT_Set_Transform)(__VA_ARGS__)
#define FT_Set_Char_Size(...) O2_FREETYPE_NATIVE(FT_Set_Char_Size)(__VA_ARGS__)
#define FT_Get_Sfnt_Table(...) O2_FREETYPE_NATIVE(FT_Get_Sfnt_Table)(__VA_ARGS__)
#define FT_Load_Sfnt_Table(...) O2_FREETYPE_NATIVE(FT_Load_Sfnt_Table)(__VA_ARGS__)
#define FT_Sfnt_Table_Info(...) O2_FREETYPE_NATIVE(FT_Sfnt_Table_Info)(__VA_ARGS__)
#define FT_Get_Sfnt_Name_Count(...) O2_FREETYPE_NATIVE(FT_Get_Sfnt_Name_Count)(__VA_ARGS__)
#define FT_Get_Sfnt_Name(...) O2_FREETYPE_NATIVE(FT_Get_Sfnt_Name)(__VA_ARGS__)
#define FT_Get_MM_Var(...) O2_FREETYPE_NATIVE(FT_Get_MM_Var)(__VA_ARGS__)
#define FT_Done_MM_Var(...) O2_FREETYPE_NATIVE(FT_Done_MM_Var)(__VA_ARGS__)
#define FT_Get_Var_Axis_Flags(...) O2_FREETYPE_NATIVE(FT_Get_Var_Axis_Flags)(__VA_ARGS__)
#define FT_Set_Var_Design_Coordinates(...) O2_FREETYPE_NATIVE(FT_Set_Var_Design_Coordinates)(__VA_ARGS__)
#define FT_Outline_New(...) O2_FREETYPE_NATIVE(FT_Outline_New)(__VA_ARGS__)
#define FT_Outline_Done(...) O2_FREETYPE_NATIVE(FT_Outline_Done)(__VA_ARGS__)
#define FT_Outline_Decompose(...) O2_FREETYPE_NATIVE(FT_Outline_Decompose)(__VA_ARGS__)
#define FT_Outline_Translate(...) O2_FREETYPE_NATIVE(FT_Outline_Translate)(__VA_ARGS__)
#define FT_Outline_Embolden(...) O2_FREETYPE_NATIVE(FT_Outline_Embolden)(__VA_ARGS__)
#define FT_Stroker_New(...) O2_FREETYPE_NATIVE(FT_Stroker_New)(__VA_ARGS__)
#define FT_Stroker_Set(...) O2_FREETYPE_NATIVE(FT_Stroker_Set)(__VA_ARGS__)
#define FT_Stroker_Done(...) O2_FREETYPE_NATIVE(FT_Stroker_Done)(__VA_ARGS__)
#define FT_Stroker_BeginSubPath(...) O2_FREETYPE_NATIVE(FT_Stroker_BeginSubPath)(__VA_ARGS__)
#define FT_Stroker_EndSubPath(...) O2_FREETYPE_NATIVE(FT_Stroker_EndSubPath)(__VA_ARGS__)
#define FT_Stroker_LineTo(...) O2_FREETYPE_NATIVE(FT_Stroker_LineTo)(__VA_ARGS__)
#define FT_Stroker_ConicTo(...) O2_FREETYPE_NATIVE(FT_Stroker_ConicTo)(__VA_ARGS__)
#define FT_Stroker_CubicTo(...) O2_FREETYPE_NATIVE(FT_Stroker_CubicTo)(__VA_ARGS__)
#define FT_Stroker_GetCounts(...) O2_FREETYPE_NATIVE(FT_Stroker_GetCounts)(__VA_ARGS__)
#define FT_Stroker_Export(...) O2_FREETYPE_NATIVE(FT_Stroker_Export)(__VA_ARGS__)

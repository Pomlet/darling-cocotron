// Pomlet. Contract: CGPDFContextAddDestinationAtPoint, CGPDFContextSetDestinationForRect and
// CGPDFContextSetURLForRect (documented signatures; Word's PDF export writes its hyperlinks and heading
// bookmarks through them) and the kCGPDFOutlineDestination keys of CGPDFContextSetOutline.
// Darling design (not observed): the file holds what PDF 32000-1 describes for these, read back through
// the public CGPDF* inspection functions:
//  - a named destination is a /Names /Dests tree entry [page /XYZ x y null] for the current page;
//  - a destination link is a borderless /Link annotation of the current page with /Rect and /Dest (name);
//  - a URL link is a /Link annotation with /A << /S /URI /URI (absolute string) >>;
//  - an outline item with a page number (one-based) and rectangle has /Dest [page /XYZ left top null], one
//    with a page number alone [page /Fit], one with a name /Dest (name).
// Points and rectangles are in the page's default user space.
// Exit codes: 10 no context, 20 the file is not a two-page document, 30 + n link annotation check n,
// 40 + n named destination check n, 50 + n outline check n.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

static BOOL stringIs(CGPDFStringRef string, NSString *expected) {
    if (string == NULL)
        return NO;
    CFStringRef text = CGPDFStringCopyTextString(string);
    BOOL result = text != NULL && [(NSString *)text isEqual: expected];
    if (text)
        CFRelease(text);
    return result;
}

static BOOL nameIs(CGPDFDictionaryRef dictionary, const char *key, const char *expected) {
    const char *name = NULL;
    return CGPDFDictionaryGetName(dictionary, key, &name) && strcmp(name, expected) == 0;
}

static BOOL numbersAre(CGPDFArrayRef array, size_t first, const CGPDFReal *expected, size_t count) {
    for (size_t i = 0; i < count; i++) {
        CGPDFReal value;
        if (!CGPDFArrayGetNumber(array, first + i, &value) || value != expected[i])
            return NO;
    }
    return YES;
}

// [page /XYZ x y null] or [page /Fit] for the given page dictionary.
static BOOL destinationIs(CGPDFArrayRef destination, CGPDFDictionaryRef page, const char *fit,
                          const CGPDFReal *point) {
    CGPDFDictionaryRef target = NULL;
    const char *name = NULL;

    if (destination == NULL || !CGPDFArrayGetDictionary(destination, 0, &target) || target != page ||
        !CGPDFArrayGetName(destination, 1, &name) || strcmp(name, fit) != 0)
        return NO;
    if (point == NULL)
        return CGPDFArrayGetCount(destination) == 2;
    return CGPDFArrayGetCount(destination) == 5 && numbersAre(destination, 2, point, 2) &&
           CGPDFArrayGetNull(destination, 4);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSMutableData *data = [NSMutableData data];
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((CFMutableDataRef)data);
    CGRect box = CGRectMake(0, 0, 200, 300);
    CGContextRef context = CGPDFContextCreate(consumer, &box, NULL);
    CGDataConsumerRelease(consumer);
    if (!context)
        return 10;

    CFDictionaryRef rect = CGRectCreateDictionaryRepresentation(CGRectMake(10, 20, 30, 40));
    NSDictionary *outline = [NSDictionary dictionaryWithObject: [NSArray arrayWithObjects:
            [NSDictionary dictionaryWithObjectsAndKeys: @"Rect", kCGPDFOutlineTitle, @2, kCGPDFOutlineDestination,
                                                        rect, kCGPDFOutlineDestinationRect, nil],
            [NSDictionary dictionaryWithObjectsAndKeys: @"Page", kCGPDFOutlineTitle, @1, kCGPDFOutlineDestination, nil],
            [NSDictionary dictionaryWithObjectsAndKeys: @"Name", kCGPDFOutlineTitle, @"Section 2",
                                                        kCGPDFOutlineDestination, nil],
            nil] forKey: (NSString *)kCGPDFOutlineChildren];
    CFRelease(rect);
    CGPDFContextSetOutline(context, (CFDictionaryRef)outline);

    CGPDFContextBeginPage(context, NULL);
    CGPDFContextSetURLForRect(context, (CFURLRef)[NSURL URLWithString: @"https://example.com/a?b=c"],
                              CGRectMake(10, 10, 50, 20));
    // A negative size is standardized.
    CGPDFContextSetDestinationForRect(context, CFSTR("Section 2"), CGRectMake(60, 60, -50, -20));
    CGPDFContextEndPage(context);

    CGPDFContextBeginPage(context, NULL);
    CGPDFContextAddDestinationAtPoint(context, CFSTR("Section 2"), CGPointMake(15, 180));
    CGPDFContextEndPage(context);
    CGPDFContextClose(context);
    CGContextRelease(context);

    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    if (!document || CGPDFDocumentGetNumberOfPages(document) != 2)
        return 20;
    CGPDFDictionaryRef page1 = CGPDFPageGetDictionary(CGPDFDocumentGetPage(document, 1));
    CGPDFDictionaryRef page2 = CGPDFPageGetDictionary(CGPDFDocumentGetPage(document, 2));

    CGPDFArrayRef annotations = NULL, border = NULL, area = NULL;
    CGPDFDictionaryRef link = NULL, action = NULL;
    CGPDFStringRef string = NULL;
    const CGPDFReal noBorder[] = {0, 0, 0}, urlRect[] = {10, 10, 60, 30}, destinationRect[] = {10, 40, 60, 60};

    if (!CGPDFDictionaryGetArray(page1, "Annots", &annotations) || CGPDFArrayGetCount(annotations) != 2)
        return 30;
    if (!CGPDFArrayGetDictionary(annotations, 0, &link) || !nameIs(link, "Type", "Annot") ||
        !nameIs(link, "Subtype", "Link") || !CGPDFDictionaryGetArray(link, "Border", &border) ||
        CGPDFArrayGetCount(border) != 3 || !numbersAre(border, 0, noBorder, 3))
        return 31;
    if (!CGPDFDictionaryGetArray(link, "Rect", &area) || !numbersAre(area, 0, urlRect, 4) ||
        !CGPDFDictionaryGetDictionary(link, "A", &action) || !nameIs(action, "S", "URI") ||
        !CGPDFDictionaryGetString(action, "URI", &string) || !stringIs(string, @"https://example.com/a?b=c"))
        return 32;
    if (!CGPDFArrayGetDictionary(annotations, 1, &link) || !nameIs(link, "Subtype", "Link") ||
        !CGPDFDictionaryGetArray(link, "Rect", &area) || !numbersAre(area, 0, destinationRect, 4) ||
        !CGPDFDictionaryGetString(link, "Dest", &string) || !stringIs(string, @"Section 2"))
        return 33;
    if (CGPDFDictionaryGetArray(page2, "Annots", &annotations))
        return 34;

    CGPDFDictionaryRef catalog = CGPDFDocumentGetCatalog(document), names = NULL, dests = NULL;
    CGPDFArrayRef entries = NULL, destination = NULL;
    const CGPDFReal namedPoint[] = {15, 180};

    if (!CGPDFDictionaryGetDictionary(catalog, "Names", &names) ||
        !CGPDFDictionaryGetDictionary(names, "Dests", &dests) || !CGPDFDictionaryGetArray(dests, "Names", &entries))
        return 40;
    if (CGPDFArrayGetCount(entries) != 2 || !CGPDFArrayGetString(entries, 0, &string) ||
        !stringIs(string, @"Section 2") || !CGPDFArrayGetArray(entries, 1, &destination))
        return 41;
    if (!destinationIs(destination, page2, "XYZ", namedPoint))
        return 42;

    CGPDFDictionaryRef outlines = NULL, item = NULL, next = NULL;
    const CGPDFReal rectTopLeft[] = {10, 60};

    if (!CGPDFDictionaryGetDictionary(catalog, "Outlines", &outlines) ||
        !CGPDFDictionaryGetDictionary(outlines, "First", &item))
        return 50;
    if (!CGPDFDictionaryGetArray(item, "Dest", &destination) || !destinationIs(destination, page2, "XYZ", rectTopLeft))
        return 51;
    if (!CGPDFDictionaryGetDictionary(item, "Next", &next) || !CGPDFDictionaryGetArray(next, "Dest", &destination) ||
        !destinationIs(destination, page1, "Fit", NULL))
        return 52;
    if (!CGPDFDictionaryGetDictionary(next, "Next", &item) || !CGPDFDictionaryGetString(item, "Dest", &string) ||
        !stringIs(string, @"Section 2"))
        return 53;

    CGPDFDocumentRelease(document);
    [pool release];
    puts("PASS");
    return 0;
}

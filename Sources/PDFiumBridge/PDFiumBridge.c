// PDFium public C ABI; loaded from an explicitly chosen absolute path, not PATH/CWD.
#include "PDFiumBridge.h"
#include <stdlib.h>
#include <math.h>
#ifdef _WIN32
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0602
#endif
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
static HMODULE pdfium;
#define symbol(name) GetProcAddress(pdfium, name)

static DWORD utf8_path(const char *path, wchar_t **result) {
    *result = NULL;
    int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
    if (!count) return GetLastError();
    wchar_t *wide = malloc((size_t)count * sizeof(*wide));
    if (!wide) return ERROR_NOT_ENOUGH_MEMORY;
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wide, count)) {
        DWORD error = GetLastError();
        free(wide);
        return error;
    }
    *result = wide;
    return ERROR_SUCCESS;
}

// Capture identity and the last-write timestamp from the same handle.
int prc_file_info(const char *path, uint64_t *values) {
    wchar_t *wide = NULL;
    if (utf8_path(path, &wide) != ERROR_SUCCESS) return 0;
    HANDLE file = CreateFileW(wide, FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
        OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    free(wide);
    if (file == INVALID_HANDLE_VALUE) return 0;
    BY_HANDLE_FILE_INFORMATION info;
    BOOL ok = GetFileInformationByHandle(file, &info);
    CloseHandle(file);
    if (!ok || (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))) return 0;
    values[0] = info.dwVolumeSerialNumber;
    values[1] = ((uint64_t)info.nFileIndexHigh << 32) | info.nFileIndexLow;
    values[2] = ((uint64_t)info.nFileSizeHigh << 32) | info.nFileSizeLow;
    values[3] = ((uint64_t)info.ftLastWriteTime.dwHighDateTime << 32) | info.ftLastWriteTime.dwLowDateTime;
    return 1;
}

uint32_t prc_publish(const char *temporary, const char *destination) {
    wchar_t *source = NULL, *target = NULL;
    DWORD error = utf8_path(temporary, &source);
    if (error == ERROR_SUCCESS) error = utf8_path(destination, &target);
    // Keep the rename on this volume and let Windows reserve the target name.
    if (error == ERROR_SUCCESS && !MoveFileExW(source, target, 0)) error = GetLastError();
    free(target);
    free(source);
    return error;
}
#else
#include <dlfcn.h>
static void *pdfium;
#define symbol(name) dlsym(pdfium, name)
#endif
typedef void *handle;
#define API(ret, name, args) static ret (*name) args
API(void, FPDF_InitLibrary, (void));
API(handle, FPDF_LoadMemDocument64, (const void *, size_t, const char *));
API(void, FPDF_CloseDocument, (handle));
API(int, FPDF_GetPageCount, (handle));
API(handle, FPDF_LoadPage, (handle, int));
API(void, FPDF_ClosePage, (handle));
API(double, FPDF_GetPageWidth, (handle));
API(double, FPDF_GetPageHeight, (handle));
API(int, FPDFPage_CountObjects, (handle));
API(handle, FPDFPage_GetObject, (handle,int));
API(int, FPDFPageObj_GetType, (handle));
API(int, FPDFImageObj_GetImagePixelSize, (handle,unsigned int *,unsigned int *));
API(int, FPDFFormObj_CountObjects, (handle));
API(handle, FPDFFormObj_GetObject, (handle,unsigned long));
API(handle, FPDFBitmap_CreateEx, (int,int,int,void *,int));
API(void, FPDFBitmap_Destroy, (handle));
API(void, FPDF_RenderPageBitmap, (handle,handle,int,int,int,int,int,int));
API(unsigned long, FPDF_GetPageLabel, (handle,int,void *,unsigned long));
API(handle, FPDFText_LoadPage, (handle));
API(void, FPDFText_ClosePage, (handle));
API(int, FPDFText_CountChars, (handle));
API(int, FPDFText_GetText, (handle,int,int,unsigned short *));

API(unsigned long, FPDFTextObj_GetText, (handle,handle,unsigned short *,unsigned long));
API(int, FPDFPageObj_GetBounds, (handle,float *,float *,float *,float *));
API(int, FPDF_PageToDevice, (handle,int,int,int,int,int,double,double,int *,int *));
API(int, FPDFPage_GetRotation, (handle));

API(int, FPDFPage_GetAnnotCount, (handle));
API(int, FPDFPage_HasTransparency, (handle));
API(int, FPDFPageObj_HasTransparency, (handle));
API(handle, FPDFPageObj_GetClipPath, (handle));
API(int, FPDFClipPath_CountPaths, (handle));
API(int, FPDFTextObj_GetTextRenderMode, (handle));
API(int, FPDFPageObj_GetFillColor, (handle,unsigned *,unsigned *,unsigned *,unsigned *));
API(int, FPDFPageObj_SetIsActive, (handle,int));
API(handle, FPDFTextObj_GetFont, (handle));
API(int, FPDFFont_GetFontData, (handle,void *,size_t,size_t *));

#include <string.h>
typedef struct { float left, top, right, bottom; } Rect;
typedef struct Writer {
    int version;
    int (*write)(struct Writer *, const void *, unsigned long);
    uint8_t *data;
    size_t size, capacity;
} Writer;
API(int, FPDF_DeviceToPage, (handle,int,int,int,int,int,int,int,double *,double *));
API(handle, FPDFPage_CreateAnnot, (handle,int));
API(void, FPDFPage_CloseAnnot, (handle));
API(int, FPDFAnnot_SetRect, (handle,const Rect *));
API(int, FPDFAnnot_SetBorder, (handle,float,float,float));
API(int, FPDFAnnot_SetColor, (handle,int,unsigned,unsigned,unsigned,unsigned));
API(int, FPDFAnnot_SetStringValue, (handle,const char *,const uint16_t *));
API(int, FPDFAnnot_SetFlags, (handle,int));
API(int, FPDF_GetSecurityHandlerRevision, (handle));
API(int, FPDF_GetSignatureCount, (handle));
API(int, FPDF_SaveAsCopy, (handle,Writer *,unsigned long));

int prc_init(const char *path) {
    if (pdfium) return 1;
#ifdef _WIN32
    wchar_t *wide = NULL;
    if (utf8_path(path, &wide) != ERROR_SUCCESS) return 0;
    pdfium = LoadLibraryExW(wide, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    free(wide);
#else
    pdfium = dlopen(path, RTLD_LOCAL | RTLD_NOW);
#endif
    if (!pdfium) return 0;
#define LOAD(name) do { *(void **)(&name) = (void *)symbol(#name); if (!name) goto fail; } while (0)
    LOAD(FPDF_InitLibrary); LOAD(FPDF_LoadMemDocument64); LOAD(FPDF_CloseDocument);
    LOAD(FPDF_GetPageCount); LOAD(FPDF_LoadPage); LOAD(FPDF_ClosePage);
    LOAD(FPDF_GetPageWidth); LOAD(FPDF_GetPageHeight);
    LOAD(FPDFPage_CountObjects); LOAD(FPDFPage_GetObject); LOAD(FPDFPageObj_GetType);
    LOAD(FPDFImageObj_GetImagePixelSize); LOAD(FPDFFormObj_CountObjects); LOAD(FPDFFormObj_GetObject);
    LOAD(FPDFBitmap_CreateEx); LOAD(FPDFBitmap_Destroy); LOAD(FPDF_RenderPageBitmap);
    LOAD(FPDF_GetPageLabel); LOAD(FPDFText_LoadPage); LOAD(FPDFText_ClosePage);
    LOAD(FPDFText_CountChars); LOAD(FPDFText_GetText);
    LOAD(FPDFPage_GetAnnotCount); LOAD(FPDFPage_HasTransparency); LOAD(FPDFPageObj_HasTransparency);
    LOAD(FPDFPageObj_GetClipPath); LOAD(FPDFClipPath_CountPaths); LOAD(FPDFTextObj_GetTextRenderMode);
    LOAD(FPDFPageObj_GetFillColor); LOAD(FPDFPageObj_SetIsActive);
    LOAD(FPDFTextObj_GetFont); LOAD(FPDFFont_GetFontData);
    LOAD(FPDF_DeviceToPage); LOAD(FPDFPage_CreateAnnot); LOAD(FPDFPage_CloseAnnot);
    LOAD(FPDFAnnot_SetRect); LOAD(FPDFAnnot_SetBorder); LOAD(FPDFAnnot_SetColor);
    LOAD(FPDFAnnot_SetStringValue); LOAD(FPDFAnnot_SetFlags); LOAD(FPDF_SaveAsCopy);
    LOAD(FPDF_GetSignatureCount); LOAD(FPDF_GetSecurityHandlerRevision);
#undef LOAD
    // Readouts are optional for older versions of the renderer.
    *(void **)(&FPDFTextObj_GetText) = (void *)symbol("FPDFTextObj_GetText");
    *(void **)(&FPDFPageObj_GetBounds) = (void *)symbol("FPDFPageObj_GetBounds");
    *(void **)(&FPDF_PageToDevice) = (void *)symbol("FPDF_PageToDevice");
    *(void **)(&FPDFPage_GetRotation) = (void *)symbol("FPDFPage_GetRotation");
    FPDF_InitLibrary(); return 1;
fail:
#ifdef _WIN32
    FreeLibrary(pdfium);
#else
    dlclose(pdfium);
#endif
    pdfium = NULL;
    return 0;
}
void *prc_document(const void *contents, size_t length) {
    return FPDF_LoadMemDocument64(contents, length, NULL);
}
void prc_close_document(void *doc) { FPDF_CloseDocument(doc); }

int prc_mark(void *page, int width, int height, const int32_t *box, const uint16_t *text, const uint8_t *color) {
    double x0, y0, x1, y1;
    if (!FPDF_DeviceToPage(page,0,0,width,height,0,box[0],box[1],&x0,&y0) ||
        !FPDF_DeviceToPage(page,0,0,width,height,0,box[2],box[3],&x1,&y1) ||
        !isfinite(x0) || !isfinite(y0) || !isfinite(x1) || !isfinite(y1)) return 0;
    Rect rect = {(float)fmin(x0,x1), (float)fmax(y0,y1), (float)fmax(x0,x1), (float)fmin(y0,y1)};
    if (rect.left >= rect.right || rect.bottom >= rect.top) return 0;
    handle annotation = FPDFPage_CreateAnnot(page, 5);
    if (!annotation) return 0;
    int success = FPDFAnnot_SetRect(annotation,&rect) &&
        FPDFAnnot_SetBorder(annotation,0,0,1.5f) &&
        FPDFAnnot_SetColor(annotation,0,color[0],color[1],color[2],255) &&
        FPDFAnnot_SetStringValue(annotation,"Contents",text) && FPDFAnnot_SetFlags(annotation,4);
    FPDFPage_CloseAnnot(annotation);
    return success;
}

static int append_block(Writer *writer, const void *data, unsigned long length) {
    if (length > 512u * 1024 * 1024 - writer->size) return 0;
    size_t needed = writer->size + length;
    if (needed > writer->capacity) {
        size_t capacity = needed + needed / 4;
        void *buffer = realloc(writer->data, capacity);
        if (!buffer) return 0;
        writer->data = buffer;
        writer->capacity = capacity;
    }
    memcpy(writer->data + writer->size, data, length);
    writer->size = needed;
    return 1;
}

uint8_t *prc_copy(void *document, size_t *size) {
    if (FPDF_GetSecurityHandlerRevision(document) != -1 || FPDF_GetSignatureCount(document) != 0) return NULL;
    Writer writer = {1, append_block, NULL, 0, 0};
    if (!FPDF_SaveAsCopy(document, &writer, 2)) {
        free(writer.data);
        return NULL;
    }
    *size = writer.size;
    return writer.data;
}
void prc_free(void *memory) { free(memory); }
int prc_pages(void *doc) { return FPDF_GetPageCount(doc); }
void *prc_page(void *doc, int i) { return FPDF_LoadPage(doc, i); }
void prc_close_page(void *p) { FPDF_ClosePage(p); }
double prc_width(void *p) { return FPDF_GetPageWidth(p); }
double prc_height(void *p) { return FPDF_GetPageHeight(p); }
static int large(handle o, int depth, unsigned *budget) {
    if (!o || !*budget) return 0;
    --*budget;
    unsigned w = 0, h = 0;
    switch (FPDFPageObj_GetType(o)) {
        case 3: return FPDFImageObj_GetImagePixelSize(o, &w, &h) && w >= 320 && h >= 320;
        case 5: if (depth < 8) {
            int n = FPDFFormObj_CountObjects(o);
            for (int i = 0; i < n && *budget; ++i)
                if (large(FPDFFormObj_GetObject(o, (unsigned long)i), depth + 1, budget)) return 1;
        }
    }
    return 0;
}
int prc_large_image(void *page) {
    unsigned budget = 100000;
    int n = FPDFPage_CountObjects(page);
    for (int i = 0; i < n && budget; ++i)
        if (large(FPDFPage_GetObject(page,i), 0, &budget)) return 1;
    return !budget; // uncertain: use scan-safe heuristics on complex pages
}
int prc_hide_simple_text(void *page) {
    if (FPDFPage_GetAnnotCount(page) != 0 || FPDFPage_HasTransparency(page)) return 0;
    int count = FPDFPage_CountObjects(page);
    if (count < 1 || count > 100000) return 0;
    int hidden = 0;
    for (int i = 0; i < count; ++i) {
        handle object = FPDFPage_GetObject(page, i);
        if (!object || FPDFPageObj_HasTransparency(object)) return 0;
        handle clip = FPDFPageObj_GetClipPath(object);
        if (clip && FPDFClipPath_CountPaths(clip) >= 0) return 0;
        int type = FPDFPageObj_GetType(object);
        if (type == 2) continue;
        if (type != 1 || FPDFTextObj_GetTextRenderMode(object) != 0) return 0;
        unsigned r, g, b, alpha;
        if (!FPDFPageObj_GetFillColor(object, &r, &g, &b, &alpha) ||
            r || g || b || alpha != 255) return 0;
        handle font = FPDFTextObj_GetFont(object);
        size_t length = 0;
        if (!font || !FPDFFont_GetFontData(font, NULL, 0, &length) || !length) return 0;
        if (!FPDFPageObj_SetIsActive(object, 0)) return 0;
        ++hidden;
    }
    return hidden > 0;
}

int prc_text_objects(void *p, int width, int height, uint16_t *values, int32_t *bounds,
                     size_t capacity, size_t stride) {
    if (!FPDFTextObj_GetText || !FPDFPageObj_GetBounds || !FPDF_PageToDevice ||
        !FPDFPage_GetRotation || FPDFPage_GetRotation(p) != 0) return 0;
    int count = FPDFPage_CountObjects(p);
    if (count < 1 || count > 10000) return 0;
    handle page_text = FPDFText_LoadPage(p);
    if (!page_text) return 0;
    size_t written = 0;
    for (int i = 0; i < count; ++i) {
        handle object = FPDFPage_GetObject(p, i);
        if (!object || FPDFPageObj_GetType(object) != 1) continue;
        if (written == capacity) { written = 0; break; }
        uint16_t *value = values + written * stride;
        unsigned long bytes = FPDFTextObj_GetText(object, page_text, NULL, 0);
        // Keep a bounding row even for oversized/unreadable objects, so they can
        // veto attribution where they overlap another text object.
        value[0] = 0;
        if (bytes >= 4 && bytes % 2 == 0 && bytes / 2 <= stride &&
            FPDFTextObj_GetText(object, page_text, value, bytes) != bytes) value[0] = 0;
        float left, bottom, right, top;
        int x0, y0, x1, y1;
        if (!FPDFPageObj_GetBounds(object, &left, &bottom, &right, &top) ||
            !isfinite(left) || !isfinite(bottom) || !isfinite(right) || !isfinite(top) ||
            !FPDF_PageToDevice(p, 0, 0, width, height, 0, left, top, &x0, &y0) ||
            !FPDF_PageToDevice(p, 0, 0, width, height, 0, right, bottom, &x1, &y1)) {
            written = 0; break;
        }
        bounds[4 * written] = x0; bounds[4 * written + 1] = y0;
        bounds[4 * written + 2] = x1; bounds[4 * written + 3] = y1;
        ++written;
    }
    FPDFText_ClosePage(page_text);
    return (int)written;
}

int prc_gray(void *p, int w, int h, uint8_t *dst) {
    handle bitmap = FPDFBitmap_CreateEx(w,h,1,dst,w);
    if (!bitmap) return 0;
    FPDF_RenderPageBitmap(bitmap,p,0,0,w,h,0,1); // include visible annotations
    FPDFBitmap_Destroy(bitmap);
    return 1;
}
int prc_label(void *d, int index, uint16_t *dest, size_t capacity) {
    unsigned long bytes = FPDF_GetPageLabel(d,index,NULL,0);
    if (bytes < 2 || bytes/2 > capacity) return 0;
    if (FPDF_GetPageLabel(d,index,dest,bytes) != bytes) return 0;
    return (int)(bytes/2-1);
}
int prc_text(void *p, uint16_t *dest, size_t capacity) {
    handle t = FPDFText_LoadPage(p);
    if (!t) return 0;
    int n = FPDFText_CountChars(t);
    if (n > (int)capacity-1) n = (int)capacity-1;
    int written = n > 0 ? FPDFText_GetText(t,0,n,dest) : 0;
    FPDFText_ClosePage(t);
    return written > 0 ? written-1 : 0;
}

// Import page content and its resources, without copying document actions,
// links or annotations. The form matrix incorporates CropBox and Rotate.
void *prc_forms_create(void) {
    typedef handle (*Create)(void);
    Create create = (Create)symbol("FPDF_CreateNewDocument");
    return create ? create() : NULL;
}

// A page form excludes annotations. For stamps, preserve their existing
// appearance on a disposable page. Other annotations retain the renderer's
// original bitmap fallback (especially interactive widgets and links).
static handle copy_page_form(handle library, handle document, int index) {
    typedef handle (*Import)(handle,handle,int);
    typedef int (*ImportPages)(handle,handle,const int *,unsigned long,int);
    typedef int (*Flatten)(handle,int);
    typedef handle (*GetAnnot)(handle,int);
    typedef int (*Subtype)(handle);
    typedef int (*HasKey)(handle,const char *);
    Import copy = (Import)symbol("FPDF_NewXObjectFromPage");
    ImportPages pages = (ImportPages)symbol("FPDF_ImportPagesByIndex");
    Flatten flatten = (Flatten)symbol("FPDFPage_Flatten");
    GetAnnot get = (GetAnnot)symbol("FPDFPage_GetAnnot");
    Subtype subtype = (Subtype)symbol("FPDFAnnot_GetSubtype");
    HasKey has = (HasKey)symbol("FPDFAnnot_HasKey");
    handle source = FPDF_LoadPage(document,index);
    if (!source) return NULL;
    int count = FPDFPage_GetAnnotCount(source);
    int stamps = pages && flatten && get && subtype && has;
    for (int i = 0; stamps && i < count; ++i) {
        handle annotation = get(source,i);
        stamps = annotation && subtype(annotation) == 13 && has(annotation,"AP");
        if (annotation) FPDFPage_CloseAnnot(annotation);
    }
    FPDF_ClosePage(source);
    if (!count) return copy(library,document,index);
    if (!stamps || count < 0) return NULL;
    handle temp = prc_forms_create();
    if (!temp) return NULL;
    handle page = pages(temp,document,&index,1,0) ? FPDF_LoadPage(temp,0) : NULL;
    int ok = page && flatten(page,0) == 1;
    if (page) FPDF_ClosePage(page);
    handle result = ok ? copy(library,temp,0) : NULL;
    FPDF_CloseDocument(temp);
    return result;
}

int prc_forms_add(handle library, handle document, int index) {
    typedef handle (*PageNew)(handle,int,double,double);
    typedef handle (*Import)(handle,handle,int);
    typedef handle (*Form)(handle);
    typedef void (*Close)(handle);
    typedef void (*Insert)(handle,handle);
    typedef int (*Generate)(handle);
    PageNew blank = (PageNew)symbol("FPDFPage_New");
    Import copy = (Import)symbol("FPDF_NewXObjectFromPage");
    Form form = (Form)symbol("FPDF_NewFormObjectFromXObject");
    Close release = (Close)symbol("FPDF_CloseXObject");
    Insert insert = (Insert)symbol("FPDFPage_InsertObject");
    Generate generate = (Generate)symbol("FPDFPage_GenerateContent");
    if (!blank || !copy || !form || !release || !insert || !generate) return 0;
    handle x = copy_page_form(library, document, index);
    if (!x) return 0;
    handle page = blank(library,FPDF_GetPageCount(library),1,1);
    handle object = page ? form(x) : NULL;
    if (object) insert(page,object);
    int ok = object && generate(page);
    if (page) FPDF_ClosePage(page);
    release(x);
    return ok ? FPDF_GetPageCount(library) : -1;
}

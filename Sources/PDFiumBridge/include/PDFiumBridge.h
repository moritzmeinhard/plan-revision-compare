#ifndef PRC_PDFIUM_H
#define PRC_PDFIUM_H
#include <stddef.h>
#include <stdint.h>
int prc_init(const char *absolute_library);
#ifdef _WIN32
// Same-volume, no-replace rename. Returns zero on success or the Win32 error.
uint32_t prc_publish(const char *temporary, const char *destination);
#endif
void *prc_document(const void *contents, size_t length);
void prc_close_document(void *document);
int prc_pages(void *document);
void *prc_page(void *document, int index);
void prc_close_page(void *page);
double prc_width(void *page);
double prc_height(void *page);
int prc_large_image(void *page);
int prc_hide_simple_text(void *page);
int prc_text_objects(void *page, int width, int height, uint16_t *values, int32_t *bounds,
                     size_t capacity, size_t stride);
int prc_gray(void *page, int width, int height, uint8_t *destination);
int prc_label(void *document, int index, uint16_t *destination, size_t capacity);
int prc_text(void *page, uint16_t *destination, size_t capacity);
#endif

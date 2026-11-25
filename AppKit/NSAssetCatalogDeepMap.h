/*
 * Copyright (C) 2026 Darling Developers
 */
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C"
#endif
// The pixels (top row first, pixelSize bytes each) of a deepmap2 body (after the 16-byte MLEC header),
// in a malloc'd buffer of *decodedLength bytes; NULL if it is not a deepmap2 bitmap of that size the codec supports.
__attribute__((visibility("hidden"))) void *NSAssetCatalogDecodeDeepMap2(const uint8_t *bytes, size_t length,
                                                                       uint32_t width, uint32_t height,
                                                                       size_t pixelSize, size_t *decodedLength);

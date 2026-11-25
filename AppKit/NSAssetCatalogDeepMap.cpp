/*
 * Copyright (C) 2026 Darling Developers
 *
 * The deepmap2 (compression 11) bitmaps of compiled asset catalogs, decoded with CoreUI's codec
 * (src/private-frameworks/CoreUI/AssetCatalog), for NSAssetCatalog.
 */
#include "NSAssetCatalogDeepMap.h"
#include "LosslessBitmap.h"

#include <cstdlib>
#include <cstring>

extern "C" void *NSAssetCatalogDecodeDeepMap2(const uint8_t *bytes, size_t length, uint32_t width, uint32_t height,
                                             size_t pixelSize, size_t *decodedLength) {
    if (pixelSize != 2 && pixelSize != 4)
        return NULL;

    car::DecodedBitmap decoded;
    car::LosslessError error;
    car::RasterFormat format = pixelSize == 2 ? car::RasterFormat::GA8 : car::RasterFormat::BGRA8;
    if (!car::DecodeDmp2(bytes, length, car::BitmapGeometry { width, height }, format, &decoded, &error) ||
        decoded.pixels.empty())
        return NULL;

    void *pixels = malloc(decoded.pixels.size());
    if (pixels == NULL)
        return NULL;

    memcpy(pixels, decoded.pixels.data(), decoded.pixels.size());
    *decodedLength = decoded.pixels.size();
    return pixels;
}

#pragma once
#include <stdint.h>
#include <stddef.h>
// NOAA CONUS MESH. Output is tenths of a millimeter, negatives are unavailable.
int mesh_decode(const uint8_t *bytes, size_t count, int product,
                int16_t *grid, size_t capacity, int32_t *utc);
// Row-major indices with at least half an inch. Returns total count.
size_t mesh_indices(const int16_t *grid, size_t count, int32_t *indices, size_t capacity);

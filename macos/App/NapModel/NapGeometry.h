#ifndef CRID_NAP_GEOMETRY_H
#define CRID_NAP_GEOMETRY_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Buffer pointers remain valid until CridReleaseNap is called.
typedef struct CridNapGeometry {
    const void *basis;
    const void *vertices;
    const float *fixedDistances;
    const uint32_t *indices;
    void *owner;
    uint32_t vertexCount;
    uint32_t indexCount;
    uint32_t distancesPerVertex;
} CridNapGeometry;

CridNapGeometry CridCreateNap(int posture);
void CridReleaseNap(CridNapGeometry geometry);

#ifdef __cplusplus
}
#endif

#endif

#ifndef CRID_NAP_GEOMETRY_H
#define CRID_NAP_GEOMETRY_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// The returned arrays hold full-precision positions, normals and material
// coordinates. All four pointers remain valid until CridReleaseNap is called.
typedef struct CridNapGeometry {
    const void *basis;
    const void *vertices;
    const uint32_t *indices;
    void *owner;
    uint32_t vertexCount;
    uint32_t indexCount;
} CridNapGeometry;

CridNapGeometry CridCreateNap(int posture);
void CridReleaseNap(CridNapGeometry geometry);

#ifdef __cplusplus
}
#endif

#endif

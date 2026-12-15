#include "NapGeometry.h"
#include "NapField.hpp"
#include <dispatch/dispatch.h>

namespace nap {
using F4 = simd_float4;

// Shared CPU/Metal format: all three coordinates, normals and shading
// parameters are ordinary single-precision floats, even on small displays.
struct Vertex {
    F4 position;
    F4 normal;
    F4 material;
};

struct Geometry {
    std::array<F4, 4> basis;
    std::vector<Vertex> points;
    std::vector<float> fixedDistances;
    std::vector<uint32_t> indices;
};
static_assert(sizeof(Vertex) == 48);
static_assert(sizeof(std::array<F4, 4>) == 64);

struct Surface {
    const Field& field;
    Geometry& result;

    void vertex(Field::Part part, V p, V n, float parameter) {
        // Interpolate smooth attributes only. The GPU draws the coat and
        // facial markings from object-space coordinates in every fragment.
        V tint = fur;
        if (part == Field::Trunk) {
            field.body(p,&tint);
        } else if (part == Field::Nose || part == Field::Near || part == Field::Far) {
            tint = field.pigment(p, {0, part, parameter});
        }
        const size_t offset=result.fixedDistances.size();
        result.fixedDistances.resize(offset+Field::probeSteps.size());
        float exposure=field.exposure(p,n,part,result.fixedDistances.data()+offset);
        result.points.push_back(Vertex{
            {p.x,p.y,p.z,float(part)}, {n.x,n.y,n.z,exposure},
            {tint.x,tint.y,tint.z,parameter}
        });
    }

    template<Field::Part P>
    void surface(V low, V high, float step) {
        constexpr bool local = P == Field::Ear || P == Field::Head || P == Field::Nose;
        auto toWorld = [&](V p) { return local ? field.cat.world(p) : p; };
        auto distance = [&](V p) {
            if constexpr (P == Field::Trunk) {
                return field.body(p);
            } else if constexpr (P == Field::Ear) {
                float hole=0;
                return field.ear(p,hole);
            } else if constexpr (P == Field::Head) {
                return field.skull(p);
            } else if constexpr (P == Field::Nose) {
                return field.tip(p);
            } else {
                return field.distance<P>(p);
            }
        };

        int nx = int((high.x-low.x)/step)+2, ny = int((high.y-low.y)/step)+2;
        int nz = int((high.z-low.z)/step)+2;
        // A pair of adjacent slices contains all cells needed for the next
        // strip of triangles. Peak temporary space is independent of depth.
        const int plane = nx*ny;
        std::vector<float> samples(2*plane);
        std::vector<int> corners(2*plane,-1);
        const int edges[3] = {1, nx, plane};
        int offsets[8];
        V vertices[8];
        for (int n=0;n<8;++n) {
            offsets[n]=(n&1)+((n>>1)&1)*nx+((n>>2)&1)*plane;
            vertices[n]=V{float(n&1),float((n>>1)&1),float((n>>2)&1)};
        }
        auto position = [&](int i, int j, int k) {
            return low + step*V{float(i),float(j),float(k)};
        };
        auto slice = [&](int z, float *output) {
            // A conservative distance bound skips unoccupied portions of
            // a slice without reducing precision at the actual surface.
            for (int j=0; j<ny; ++j) {
                int i=0;
                while(i<nx) {
                    float d=distance(position(i,j,z));
                    int run = std::clamp(int(abs(d)*.67f/step)-1,1,nx-i);
                    std::fill_n(output+j*nx+i,run,d);
                    i+=run;
                }
            }
        };
        slice(0,samples.data());
        for (int k=0;k<nz-1;++k) {
            slice(k+1,samples.data()+plane);
            for(int j=0;j<ny-1;++j)for(int i=0;i<nx-1;++i) {
                int base=i+nx*j;
                auto distances=samples.data()+base;
                int mask=0;
                for (int c=0;c<8;++c) if(distances[offsets[c]]<0) mask|=1<<c;
                if(mask==0 || mask==255) continue;
                V mean{0,0,0};
                int count=0;
                for(int n=0;n<8;++n)for(int axis=0;axis<3;++axis) {
                    int m=n|(1<<axis);
                    if(m==n || ((mask>>n)&1)==((mask>>m)&1))continue;
                    float a=distances[offsets[n]], b=distances[offsets[m]];
                    mean+=lerp(vertices[n],vertices[m],a/(a-b));
                    ++count;
                }
                V v=position(i,j,k) + mean*(step/count);
                V p=toWorld(v);
                constexpr float e=.00075f;
                V x{e,0,0}, y{0,e,0}, z{0,0,e};
                V n{distance(v+x)-distance(v-x),distance(v+y)-distance(v-y),distance(v+z)-distance(v-z)};
                if constexpr (local) n=field.cat.lateral*n.x+field.cat.crown*n.y+field.cat.forward*n.z;
                n = simd_length_squared(n) < 1e-14f ? V{0,0,1} : unit(n);
                float opening=0;
                if constexpr (P == Field::Ear) field.ear(v,opening);
                corners[plane+base]=int(result.points.size());
                vertex(P,p,n,opening);

                for(int axis=0;axis<3;++axis) {
                    if ((mask&1)==((mask>>(1<<axis))&1))continue;
                    if ((!i && axis!=0) || (!j && axis!=1) || (!k && axis!=2)) continue;
                    int a=edges[(axis+1)%3], b=edges[(axis+2)%3];
                    if(((mask&1)==0)!=local) std::swap(a,b);
                    int root=base+plane;
                    int c=corners[root], u=corners[root-a], w=corners[root-a-b], t=corners[root-b];
                    if (u<0 || w<0 || t<0) continue;
                    for(int value:{c,u,w,c,w,t}) result.indices.push_back(uint32_t(value));
                }
            }
            std::copy_n(samples.data()+plane,plane,samples.data());
            std::copy_n(corners.data()+plane,plane,corners.data());
            std::fill_n(corners.data()+plane,plane,-1);
        }
    }

    // Transport a round cross-section along the tail's curved centerline.
    // Arc length follows the skin when the tip moves, so no ring slides.
    void tail() {
        constexpr uint32_t sides=72;
        const auto& curve=field.tail;
        V across{0,0,1};
        for (size_t i=0; i<=curve.size(); ++i) {
            const TailSegment& segment=curve[min(i,curve.size()-1)];
            bool end=i==curve.size();
            V axis=unit(segment.delta);
            if (i>0 && !end) axis=unit(axis+unit(curve[i-1].delta));
            across=unit(across-axis*simd_dot(across,axis));
            V up=simd_cross(axis,across);
            V center=segment.origin+(end?1.f:0.f)*segment.delta;
            float arc=segment.start+(end?segment.length:0.f);
            for (int cap=0; cap<=(end?17:0); ++cap) {
                float angle=cap*1.57079632679f/18;
                uint32_t first=uint32_t(result.points.size());
                for (uint32_t j=0; j<sides; ++j) {
                    float a=j*6.28318530718f/sides;
                    V n=(across*std::cos(a)+up*std::sin(a))*std::cos(angle)+axis*std::sin(angle);
                    vertex(Field::Tail,center+segment.r0*n,n,arc);
                    if (i==0) continue;
                    uint32_t next=first+(j+1)%sides, here=first+j;
                    for (auto value:{here,here-sides,next-sides,here,next-sides,next}) {
                        result.indices.push_back(value);
                    }
                }
            }
        }
        // Close the base inside the pelvis and share one vertex at the tip.
        // A stack of coincident poles would leave a seam under deformation.
        const auto tip = uint32_t(result.points.size());
        const auto& last = curve.back();
        V tangent = unit(last.delta);
        vertex(Field::Tail,last.origin+last.delta+tangent*last.r0,tangent,last.start+last.length);
        vertex(Field::Tail,curve.front().origin,-unit(curve.front().delta),0);
        for (uint32_t j=0; j<sides; ++j) {
            const auto k=(j+1)%sides;
            for (auto value : {tip,tip-sides+j,tip-sides+k,tip+1,k,j}) {
                result.indices.push_back(value);
            }
        }
    }

    void build(Field::Part part) {
        V pad{.427f,.427f,.427f};
        auto low=[](const Limb& l){return simd_min(simd_min(l.root,l.hinge),simd_min(l.wrist,l.digits));};
        auto high=[](const Limb& l){return simd_max(simd_max(l.root,l.hinge),simd_max(l.wrist,l.digits));};
        const auto& c=field.cat;
        switch (part) {
        case Field::Trunk:
            surface<Field::Trunk>(V{-2.7f,-1.52f,-.28f},V{1.98f,1.68f,2.01f},.0175f);
            break;
        case Field::Haunch:
        case Field::Chest:
            break; // Incorporated into the torso's continuous skin.
        case Field::Near: surface<Field::Near>(low(c.nearArm)-pad,high(c.nearArm)+pad,.014f); break;
        case Field::Far: surface<Field::Far>(low(c.farArm)-pad,high(c.farArm)+pad,.014f); break;
        case Field::Head: surface<Field::Head>(V{-.79f,-.76f,-.8f},V{.79f,.80f,.94f},.0145f); break;
        case Field::Ear: surface<Field::Ear>(V{-1.1f,-.25f,-.71f},V{1.1f,1.06f,.39f},.012f); break;
        case Field::Nose: surface<Field::Nose>(V{-.16f,-.26f,.64f},V{.16f,.01f,.88f},.0055f); break;
        case Field::Tail: tail(); break;
        }
    }
};

struct Job {
    const Field field;
    std::array<Geometry,9> pieces;
    Job(int posture):field(posture){}
    static void make(void *context,size_t i) {
        auto& job=*static_cast<Job*>(context);
        Surface{job.field, job.pieces[i]}.build(Field::Part(i));
    }
};
}

extern "C" CridNapGeometry CridCreateNap(int posture) {
    using namespace nap;
    if (posture<0 || posture>2) return {};
    Job job(posture);
    dispatch_apply_f(job.pieces.size(),DISPATCH_APPLY_AUTO,&job,Job::make);
    auto geometry=new Geometry;
    size_t points=0, indices=0;
    for(const auto& piece:job.pieces) {
        points+=piece.points.size();
        indices+=piece.indices.size();
    }
    geometry->points.reserve(points);
    geometry->fixedDistances.reserve(points*Field::probeSteps.size());
    geometry->indices.reserve(indices);
    for(const auto& piece:job.pieces) {
        uint32_t offset=uint32_t(geometry->points.size());
        geometry->points.insert(geometry->points.end(),piece.points.begin(),piece.points.end());
        geometry->fixedDistances.insert(geometry->fixedDistances.end(),piece.fixedDistances.begin(),piece.fixedDistances.end());
        for(auto i:piece.indices) geometry->indices.push_back(i+offset);
    }
    const auto& c=job.field.cat;
    geometry->basis={simd_make_float4(c.head,job.field.earSlant(true)),
                     simd_make_float4(c.lateral/1.092f,job.field.earSlant(false)),
                     simd_make_float4(c.crown/1.092f,0),simd_make_float4(c.forward/1.092f,0)};
    return {geometry->basis.data(),geometry->points.data(),geometry->fixedDistances.data(),
            geometry->indices.data(),geometry,uint32_t(points),uint32_t(indices),uint32_t(Field::probeSteps.size())};
}

extern "C" void CridReleaseNap(CridNapGeometry mesh) {
    delete static_cast<nap::Geometry*>(mesh.owner);
}

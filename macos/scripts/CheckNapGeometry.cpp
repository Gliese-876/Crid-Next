// Exercise the exact vertex and index streams transferred to Metal, even
// when CI runs without an attached display or graphics device.
#include "NapField.hpp"
#include "NapGeometry.h"
#include <cmath>
#include <cstdio>
#include <unordered_map>

static void require(bool valid, const char *message) {
    if (valid) return;
    std::fprintf(stderr,"FAIL  %s\n", message);
    std::exit(1);
}

static void matchingLimbs(const nap::Limb& left, const nap::Limb& right) {
    using nap::len;
    require(std::abs(len(left.root-left.hinge)-len(right.root-right.hinge)) < .0001f,
            "The upper segments must have the same length");
    require(std::abs(len(left.wrist-left.hinge)-len(right.wrist-right.hinge)) < .0001f,
            "A new pose must not stretch an arm");
    require(std::abs(len(left.digits-left.wrist)-len(right.digits-right.wrist)) < .0001f,
            "The ankle and paw must stay connected");
}

int main() {
    for(int pose=0;pose<3;++pose) {
        const nap::Field field(pose);
        const auto& rig=field.cat;
        matchingLimbs(rig.nearArm,rig.farArm);
        matchingLimbs(rig.nearLeg,rig.farLeg);
        auto model=CridCreateNap(pose);
        require(model.vertices && model.indices && model.basis && model.indexCount%3==0,"Incomplete mesh");
        require(model.fixedDistances && model.distancesPerVertex==nap::Field::probeSteps.size(),
                "Missing contact probes");
        const auto *axes=static_cast<const simd_float4*>(model.basis);
        require(axes[0].w==field.earSlant(true) && axes[1].w==field.earSlant(false),
                "Wrong ear orientation in the Metal basis");
        const auto *vertices=static_cast<const float*>(model.vertices);
        std::unordered_map<uint64_t, int> adjacency;
        size_t earShadows=0;
        for(uint32_t i=0;i<model.vertexCount;++i) {
            const auto *vertex=vertices+12*i;
            for(int j=0;j<12;++j) require(std::isfinite(vertex[j]),"Non-finite position or material");
            auto normal=nap::V{vertex[4],vertex[5],vertex[6]};
            require(std::abs(nap::len(normal)-1.f)<.001f,"A vertex lost its normal");
            require(vertex[7]>=0 && vertex[7]<=1,"Occlusion outside the valid range");
            // Reconstruct the still pose independently. The fixed probes must
            // leave room for the moving shell to both cover and uncover skin.
            if (i%17==0) {
                const auto p=nap::V{vertex[0],vertex[1],vertex[2]};
                const auto part=nap::Field::Part(int(vertex[3]));
                float blocked=0,weight=.38f;
                for(size_t j=0;j<model.distancesPerVertex;++j) {
                    const float step=nap::Field::probeSteps[j];
                    const auto sample=p+normal*step;
                    float distance=model.fixedDistances[model.distancesPerVertex*i+j];
                    require(std::isfinite(distance),"Non-finite occlusion distance");
                    if(part==nap::Field::Ear) distance=std::min(distance,field.distance<nap::Field::Head>(sample));
                    const float shell=field.distance<nap::Field::Ear>(sample);
                    if(part==nap::Field::Head && shell<std::min(step,distance)) ++earShadows;
                    distance=std::min(distance,shell);
                    require(std::abs(field.sample(sample,part!=nap::Field::Trunk).distance-distance)<.0001f,
                            "An occlusion probe belongs to another vertex");
                    blocked+=weight*nap::sat(1.f-distance/step);
                    weight*=.81f;
                }
                require(std::abs(1.f-.60f*nap::sat(blocked)-vertex[7])<.0001f,"Static lighting changed");
            }
        }
        require(earShadows>0,"Ear shadow was baked into the fixed part of the model");
        for(uint32_t i=0;i<model.indexCount;i+=3) {
            for(uint32_t e=0;e<3;++e) {
                auto a=model.indices[i+e], b=model.indices[i+(e+1)%3];
                require(a<model.vertexCount && b<model.vertexCount && a!=b,"Invalid triangle index");
                require(vertices[12*a+3]==vertices[12*b+3],"A triangle crosses two independent surfaces");
                uint64_t edge=uint64_t(std::min(a,b))<<32 | std::max(a,b);
                ++adjacency[edge];
            }
        }
        for(const auto& entry:adjacency) require(entry.second==2,"Open edge or intersecting faces");
        std::printf("PASS  Pose %d, %u vertices and %u triangles\n",pose+1,model.vertexCount,model.indexCount/3);
        CridReleaseNap(model);
    }
}

#pragma once

// Pose and surface definitions shared by the interactive Metal mesh and the offline Today renderer.
#include <simd/simd.h>
#include <cstdint>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <thread>
#include <vector>

namespace nap {
using V = simd_float3;
using std::abs;
using std::min;
using std::max;
using std::sqrt;

inline float sat(float x) { return std::clamp(x, 0.f, 1.f); }
inline float ramp(float a, float b, float x) {
    float t = sat((x - a) / (b - a));
    return t * t * (3 - 2 * t);
}
inline V lerp(V a, V b, float t) { return a + (b - a) * t; }
inline V unit(V a) { return simd_normalize(a); }
inline float len(V a) { return simd_length(a); }
inline float sq(float a) { return a * a; }
inline V rgb(int hex) {
    return V{float((hex >> 16) & 255), float((hex >> 8) & 255), float(hex & 255)} / 255.f;
}

struct Limb {
    V root, hinge, wrist, digits;
    // Two-bone inverse kinematics with a bend direction supplied by the pose.
    // Opposite limbs share bone lengths even when one paw is mostly hidden.
    void solve(float upper, float lower, float foot) {
        wrist = digits + unit(wrist-digits)*foot;
        V axis = unit(wrist-root);
        V hint = hinge-root;
        V bend = unit(hint-axis*simd_dot(axis,hint));
        float span = len(wrist-root);
        if (span > upper+lower || span < abs(upper-lower)) std::abort();
        float along = (sq(upper) + sq(span) - sq(lower))/(2*span);
        hinge = root + axis*along + bend*sqrt(max(0.f,sq(upper)-sq(along)));
    }
};

// Both front legs bend back at the elbow and return underneath the jaw.
// Both hind legs fold forward at the knee and back toward the hock. Their
// feet are tucked under the trunk, behind the near thigh and the tail.
struct Pose {
    V sacrum{-1.31f,.19f,.83f};
    V lumbar{-.70f,.56f,1.16f};
    V thorax{.04f,.62f,1.05f};
    V withers{.643f,.298f,1.044f};
    V atlas{.865f,-.079f,.963f};
    V head{.738f,-.678f,.946f};

    Limb nearArm{{.342f,-.055f,.765f}, {.025f,-.371f,.292f}, {.384f,-.917f,.211f}, {.572f,-1.188f,.205f}};
    Limb farArm{{.931f,.298f,.75f}, {1.129f,.026f,.303f}, {1.18f,-.486f,.209f}, {1.031f,-.810f,.186f}};
    Limb nearLeg{{-1.04f,-.025f,.775f}, {-.388f,-.47f,.448f}, {-1.12f,-.61f,.195f}, {-.48f,-.827f,.158f}};
    Limb farLeg{{-.98f,.585f,.78f}, {-.32f,.51f,.28f}, {-.94f,.49f,.17f}, {-.33f,.226f,.15f}};

    // The head is pitched down towards the supporting paw. Its face is
    // rotated away from the camera, exposing the crown and only one eyelid.
    V forward = unit(V{-.505f,-.716f,-.478f});
    V sideAxis = unit(V{forward.y,-forward.x,0});
    V lateral = unit(sideAxis*.958f + simd_cross(sideAxis, forward)*.287f);
    V crown = unit(simd_cross(lateral, forward));

    int posture;
    explicit Pose(int index) : posture(index) {
        if (index == 1) {
            // Belly up. One wrist folds over the chest while the other paw
            // hangs to the side. The back of the skull rests on the floor.
            sacrum = V{-1.29f,.07f,.492f};
            lumbar = V{-.625f,.039f,.44f};
            thorax = V{.047f,.112f,.446f};
            withers = V{.678f,.083f,.452f};
            atlas = V{.982f,-.092f,.527f};
            head = V{1.32f,-.124f,.705f};
            forward = unit(V{.113f,-.558f,.819f});
            nearArm = Limb{{.519f,-.391f,.855f},{.177f,-.695f,1.265f},
                           {.616f,-.475f,1.601f},{.601f,-.194f,1.413f}};
            farArm = Limb{{.581f,.492f,.864f},{.277f,.786f,1.157f},
                          {.667f,.592f,1.553f},{.783f,.301f,1.437f}};
            nearLeg = Limb{{-.841f,-.273f,.727f},{-1.173f,-.904f,1.011f},
                           {-1.636f,-.681f,.609f},{-2.167f,-.903f,.666f}};
            farLeg = Limb{{-.790f,.445f,.695f},{-.884f,1.059f,1.049f},
                          {-1.453f,.956f,.713f},{-1.838f,1.034f,1.260f}};
            lateral = unit(simd_cross(forward,V{.948f,.168f,-.23f}));
        } else if (index == 2) {
            // A bent forearm lies across the brow, leaving the far paw on
            // the ground. The head rolls toward the raised wrist.
            head = V{.764f,-.55f,.883f};
            atlas = V{.765f,-.02f,1.f};
            forward = unit(V{.206f,-.892f,-.36f});
            nearArm = Limb{{.263f,-.126f,.721f},{-.061f,-.718f,.404f},
                           {.422f,-1.136f,.63f},{.682f,-1.277f,.812f}};
            farArm = Limb{{.975f,.316f,.744f},{1.15f,-.054f,.29f},
                          {1.167f,-.708f,.202f},{1.035f,-1.037f,.206f}};
            sideAxis = unit(V{forward.y,-forward.x,0});
            lateral = unit(sideAxis*.868f - simd_cross(sideAxis,forward)*.496f);
        }
        crown = unit(simd_cross(lateral,forward));
        for (Limb *leg : {&nearArm, &farArm}) leg->solve(.605f,.579f,.343f);
        for (Limb *leg : {&nearLeg, &farLeg}) leg->solve(.84f,.718f,.670f);
    }

    V local(V p) const {
        V q = (p - head) / 1.092f;
        return {simd_dot(q,lateral), simd_dot(q,crown), simd_dot(q,forward)};
    }
    V world(V p) const { return head + 1.092f*(lateral*p.x + crown*p.y + forward*p.z); }
};

const V fur = rgb(0x5F7CA6);
const V pale = rgb(0xA4BEEB);
const V stripeBlue = rgb(0x9DBBE8);
const V cream = rgb(0xFFF0DB);
const V peach = rgb(0xFFAA77);
const V nose = rgb(0xEF8555);
const V dark = rgb(0x172A47);

inline float oval(V p, V c, V radii) {
    V a = (p - c) / radii;
    float k = len(a);
    return k * (k - 1.f) / max(.00001f, len(a/radii));
}
inline float link(V p, V a, V b, float ra, float rb) {
    V axis = b-a;
    float t = sat(simd_dot(p-a,axis) / simd_dot(axis,axis));
    return len(p-a-axis*t) - (ra + (rb-ra)*t);
}
inline float smooth(float a, float b, float k) {
    float t = sat(.5f + .5f * (b-a) / k);
    return b + (a-b)*t - k*t*(1.f-t);
}

struct TailSegment {
    V origin, delta;
    float inverseSquare, start, length, r0, dr;
};

struct Field {
    const Pose cat;
    const std::vector<TailSegment> tail;
    explicit Field(int index) : cat(index),tail(tailCurve()) {}

    std::vector<TailSegment> tailCurve() const {
        V points[] = {cat.sacrum, {-1.54f,-.02f,.64f}, {-1.663f,-.38f,.443f},
            {-1.534f,-.862f,.305f}, {-1.237f,-1.172f,.261f}, {-.752f,-1.329f,.249f},
            {-.304f,-1.319f,.262f}, {.019f,-1.332f,.276f}, {.212f,-1.365f,.299f}};
        if (cat.posture == 1) {
            points[1] = V{-1.53f,-.23f,.323f};
            points[2] = V{-1.744f,-.641f,.253f};
            points[3] = V{-1.691f,-1.087f,.240f};
            points[4] = V{-1.382f,-1.343f,.230f};
            points[5] = V{-.980f,-1.402f,.236f};
            points[6] = V{-.549f,-1.312f,.247f};
            points[7] = V{-.252f,-1.251f,.279f};
            points[8] = V{.039f,-1.363f,.376f};
        } else if (cat.posture == 2) {
            points[5] = V{-.791f,-1.376f,.258f};
            points[6] = V{-.239f,-1.494f,.264f};
            points[7] = V{.176f,-1.535f,.264f};
            points[8] = V{.531f,-1.495f,.275f};
        }
        constexpr int n = int(std::size(points));
        auto point = [&](float i) {
            int a = min(int(i), n-2);
            V p = points[max(a-1,0)], q = points[a], r = points[a+1], s = points[min(a+2,n-1)];
            float t = i-a;
            return q + .5f*t*((r-p) + t*((2.f*p-5.f*q+4.f*r-s) + t*(3.f*q-p-3.f*r+s)));
        };
        auto radius = [this](float) { return cat.posture == 1 ? .194f : .259f; };
        std::vector<TailSegment> segments;
        float travelled = 0;
        for (int i = 0; i < 6*(n-1); ++i) {
            float f = float(i)/6.f, g = float(i+1)/6.f;
            V a = point(f), d = point(g)-a;
            segments.push_back({a, d, 1.f/simd_dot(d,d), travelled, len(d), radius(f), radius(g)-radius(f)});
            travelled += len(d);
        }
        return segments;
    }

    inline float tailField(V p, float& arc) const {
        const float box = max({p.x - .81f, p.y - .46f, p.z - .94f});
        if (box > .75f) return box;
        float closest = 8;
        for (const auto& segment : tail) {
            V u = p-segment.origin;
            float t = sat(simd_dot(u,segment.delta)*segment.inverseSquare);
            V v = u-segment.delta*t;
            float d = simd_dot(v,v);
            if (d > sq(max(0.f, closest+.261f))) continue;
            d = sqrt(d)-segment.r0-t*segment.dr;
            if (d < closest) {
                closest = d;
                arc = segment.start + t*segment.length;
            }
        }
        return closest;
    }

    inline float paw(V p, const Limb& limb) const {
        V direction = unit(limb.digits-limb.wrist);
        V across = unit(V{-direction.y,direction.x,0});
        V high = unit(simd_cross(direction,across));
        V offset = p-limb.digits;
        V v{simd_dot(offset,direction),simd_dot(offset,across),simd_dot(offset,high)};
        float d = oval(v, V{-.05f,0,.014f}, V{.304f,.247f,.198f});
        // The three soft lobes are the tips of the same foot, with the toes
        // slightly fanned out in the direction of the wrist.
        for (int i = -1; i <= 1; ++i) {
            V toe{.127f + .044f*(1-abs(i)), .133f*i, -.012f};
            d = smooth(d, oval(v,toe, V{.155f,.121f,.154f}), .035f);
        }
        return d;
    }

    inline float arm(V p, const Limb& a) const {
        float upper = link(p,a.root,a.hinge,.291f,.214f);
        float lower = link(p,a.hinge,a.wrist,.201f,.172f);
        float hand = link(p,a.wrist,a.digits,.177f,.18f);
        return smooth(smooth(upper,lower,.11f),smooth(hand,paw(p,a),.083f),.115f);
    }

    inline float leg(V p, const Limb& a) const {
        float thigh = link(p,a.root,a.hinge,.401f,.30f);
        float shin = link(p,a.hinge,a.wrist,.268f,.168f);
        float foot = link(p,a.wrist,a.digits,.14f,.145f);
        return smooth(smooth(thigh,shin,.19f),foot,.076f);
    }

    inline float torso(V p) const {
        float pelvis = oval(p, V{-.825f,.247f,.827f}, V{.93f,.958f,.829f});
        float ribs = oval(p, V{-.104f,.412f,.834f}, V{1.244f,.85f,.80f});
        float chest = oval(p, V{.61f,.21f,.74f}, V{.75f,.746f,.71f});
        float spine = smooth(link(p,cat.sacrum,cat.lumbar,.32f,.481f),
                             link(p,cat.lumbar,cat.thorax,.45f,.48f),.17f);
        spine = smooth(spine, link(p,cat.thorax,cat.withers,.466f,.412f),.163f);
        float d = smooth(smooth(pelvis,ribs,.414f),chest,.27f);
        d = smooth(d,spine,.198f);
        d = smooth(d,link(p,cat.withers,cat.atlas,.47f,.409f),.132f);
        return smooth(d,link(p,cat.atlas,cat.head,.41f,.43f),.128f);
    }

    // Distance to a planar tapered capsule with circular fillets at both ends.
    // Project to the common tangent before clamping, so each ear rounds into its tip.
    inline float roundedCone(float r, float y, float h, float bottom, float top) const {
        float slope = (top-bottom)/h;
        float t = std::clamp(y + r*slope/sqrt(1.f-sq(slope)),0.f,h);
        return sqrt(sq(r)+sq(y-t))-bottom-slope*t;
    }

    float earSlant(bool near) const {
        return cat.posture == 2 ? (near ? .66f : .32f) : cat.posture == 1 ? .56f : (near ? .132f : .908f);
    }

    inline float ear(V q, float& opening) const {
        const bool near = q.x > 0;
        const float h = near ? .422f : .456f;
        const float base = .249f;
        float t = (q.y-base)/h;
        float x = abs(q.x) - (.403f + (near ? .242f : .198f)*t);
        float z = q.z + .149f + (near ? .161f : .093f)*t;
        float a = earSlant(near);
        float b = sqrt(1.f-a*a);
        float u = b*x - a*z;
        float v = a*x + b*z;
        float shell = roundedCone(sqrt(sq(u)+sq(2.16f*v)), q.y-base, h, .373f, .122f);
        float border = roundedCone(abs(u), q.y-base-.055f, h-.100f, .218f, .081f);
        opening = max(border,.015f-v);
        // End each ear inside the skull, before the two hidden bases can
        // intersect on the midline and introduce a non-manifold edge.
        return max(.081f-abs(q.x),shell*.47f+.028f*(1.f-ramp(-.09f,.022f,opening)));
    }

    inline float skull(V q) const {
        float base = oval(q, V{0,.022f,-.041f}, V{.670f,.595f,.657f});
        base = smooth(base, oval(q, V{0,-.20f,.191f}, V{.581f,.37f,.479f}),.17f);
        float muzzle = oval(V{abs(q.x),q.y,q.z}, V{.113f,-.196f,.568f}, V{.227f,.187f,.201f});
        return smooth(base,muzzle,.094f);
    }

    inline float tip(V q) const {
        float breadth = .078f + .027f*std::clamp((q.y+.116f)*15.f,-1.f,1.f);
        return .8f*oval(q, V{0,-.122f,.750f}, V{breadth,.052f,.052f});
    }

    enum Part { Trunk, Haunch, Chest, Near, Far, Head, Ear, Nose, Tail };
    struct Hit {
        float distance;
        Part part;
        float phase = 0;
        void add(float d, Part next, float aux = 0) {
            if (d < distance) { distance = d; part = next; phase = aux; }
        }
    };

    // Keep intersecting parts as distinct, smooth surfaces. In particular a
    // face never shares either its normals or its material with a nearby paw.
    template <Part P> inline float distance(V p) const {
        if constexpr (P == Trunk) {
            if (cat.posture == 1) {
                float belly = oval(p, V{-.28f,.065f,.704f}, V{1.32f,.74f,.704f});
                float chest = oval(p, V{.50f,.058f,.704f}, V{.69f,.677f,.704f});
                float spine = smooth(belly,chest,.25f);
                return smooth(spine,link(p,cat.withers,cat.head,.507f,.37f),.109f);
            }
            return smooth(torso(p),leg(p,cat.farLeg),.238f);
        } else if constexpr (P == Haunch) {
            if (cat.posture == 1) {
                float near = smooth(leg(p,cat.nearLeg),paw(p,cat.nearLeg),.085f);
                float far = smooth(leg(p,cat.farLeg),paw(p,cat.farLeg),.085f);
                return min(near, far);
            }
            float hip = oval(p,V{-.770f,-.426f,.725f},V{.852f,.835f,.735f});
            return smooth(hip,leg(p,cat.nearLeg),.106f);
        } else if constexpr (P == Chest) {
            return cat.posture == 1 ? 10.f : oval(p,V{.012f,-.247f,.438f},V{.747f,.650f,.442f});
        } else if constexpr (P == Near) {
            return arm(p,cat.nearArm);
        } else if constexpr (P == Far) {
            return arm(p,cat.farArm);
        } else if constexpr (P == Head) {
            return skull(cat.local(p));
        } else if constexpr (P == Ear) {
            float opening = 0;
            return ear(cat.local(p),opening);
        } else if constexpr (P == Nose) {
            return tip(cat.local(p));
        } else {
            float arc = 0;
            return tailField(p,arc);
        }
    }

    // Blend the outer skin, not just the colors. The normal varies
    // continuously from the spine into the thigh and the chest.
    inline float body(V p, V* weights = nullptr) const {
        float back = distance<Trunk>(p);
        float thigh = distance<Haunch>(p);
        float extent = cat.posture == 1 ? .107f : .016f;
        float flank = smooth(back,thigh,extent);
        float chest = distance<Chest>(p);
        if (weights) {
            float pelvisBlend = sat(.5f+.5f*(back-thigh)/extent);
            float bibBlend = sat(.5f+.5f*(flank-chest)/.098f);
            float toes = cat.posture == 1 ? ramp(.426f,.266f,min(len(p-cat.farLeg.digits),len(p-cat.nearLeg.digits))) : 0.f;
            *weights=V{pelvisBlend,bibBlend,toes};
        }
        return smooth(flank,chest,.098f);
    }

    inline Hit sample(V p, bool includeBody = true, bool includeEars = true, bool includeHead = true) const {
        Hit hit{includeBody ? body(p) : 10.f,Trunk};
        hit.add(distance<Near>(p),Near);
        hit.add(distance<Far>(p),Far);
        if (includeHead) hit.add(distance<Head>(p),Head);
        if (includeEars) {
            float opening=0;
            float shell=ear(cat.local(p),opening);
            hit.add(shell,Ear,opening);
        }
        hit.add(distance<Nose>(p),Nose);
        float arc=0;
        float tailDistance=tailField(p,arc);
        hit.add(tailDistance,Tail,arc);
        return hit;
    }

    inline float band(float x, float center, float radius, float blend=.009f) const {
        return sat(radius / blend)*(1.f-ramp(radius-blend,radius+blend,abs(x-center)));
    }

    V faceColor(V p) const {
        const float side = abs(p.x);
        const float up = p.y;
        const float front = p.z;
        float split = -.002f - side*.198f + .225f*std::exp(-sq(side/.143f));
        float sock = (1.f-ramp(split-.052f,split+.045f,up))*ramp(.128f,.414f,front);
        V color = lerp(fur,cream,sock);
        if (up > .12f && front > -.04f) {
            float fade = ramp(.12f,.56f,up);
            float stripe = max(band(side,0,.074f*sqrt(fade)),band(side,.158f+.125f*fade,.078f*sqrt(fade)));
            color = lerp(color,pale, stripe*ramp(.12f,.16f,up)*ramp(-.15f,.158f,front)*.82f);
        }
        if (front > .26f) {
            const float t = (side-.315f)/.173f;
            float taper = max(0.f, 1-sq(t));
            float closed = .017f + .064f*t*t + .043f*t;
            if (taper > 0) {
                float brow = .036f*taper;
                color = lerp(color,cream,band(up,closed+brow+.025f,brow,.008f));
                color = lerp(color,dark,band(up,closed,.028f*sqrt(taper),.005f));
            }
            for (int i=0; i<2; ++i) {
                float v = (side-.204f)/(.357f-i*.028f);
                if (v>0 && v<1) {
                    float arc = -.104f-.057f*i+.104f*v-.067f*v*v+.012f*i*v;
                    color = lerp(color,cream,band(up,arc,.014f*std::sin(3.141593f*v),.004f));
                }
            }
        }
        return color;
    }

    V pigment(V p, Hit hit) const {
        if (hit.part == Trunk) {
            V weights;
            body(p,&weights);
            V base=lerp(pattern(p,hit),pattern(p,{0,Haunch}),weights.x);
            return lerp(base,pattern(p,{0,Chest}),weights.y);
        }
        return pattern(p,hit);
    }

    V pattern(V p, Hit hit) const {
        switch (hit.part) {
        case Nose: return nose;
        case Ear: return lerp(peach,fur,ramp(-.005f,.005f,hit.phase));
        case Head: return faceColor(cat.local(p));
        case Near:
        case Far: {
            const auto& leg = hit.part == Near ? cat.nearArm : cat.farArm;
            return lerp(fur,cream,ramp(.425f,.295f,len(p-leg.digits)));
        }
        case Chest: return lerp(cream,fur,ramp(.33f,.725f,p.z));
        case Trunk: {
            if (cat.posture == 1) {
                float side = abs(p.y-.06f);
                float z = 1.38f-p.z;
                float width = ramp(.43f,1.18f,z);
                float t = p.x + .49f*sq(p.y-.04f);
                float mask = max({band(t,-.75f,.109f*width),band(t,-.18f,.132f*width),band(t,.35f,.105f*width)});
                float white = ramp(.56f,.37f,side)*ramp(.716f,.53f,z);
                return lerp(lerp(fur,pale,mask*.83f),cream,white);
            }
            // Spinal markings fan towards the flank. Make the tips taper before
            // the light belly instead of painting parallel rings round the cat.
            float u = p.x + .46f*(p.y-.28f) - .33f*(1.41f-p.z);
            float f = ramp(-.24f,.51f,p.y) * ramp(.77f,1.26f,p.z);
            float w = .123f * sqrt(f);
            float marks = max({band(u,-.925f,w*.81f), band(u,-.399f,w), band(u,.137f,w*.95f), band(u,.617f,w*.73f)});
            return lerp(fur, stripeBlue, .84f*marks);
        }
        case Haunch: {
            if (cat.posture == 1) {
                float nearToe = min(len(p-cat.farLeg.digits),len(p-cat.nearLeg.digits));
                return lerp(fur,cream,ramp(.426f,.266f,nearToe));
            }
            V q = p - V{-.77f,-.426f,.725f};
            float u=q.x, v=q.z-.12f*q.y;
            float a = ramp(-.77f,-.48f,u)*ramp(.28f,-.47f,u);
            float b = ramp(-.81f,-.43f,u)*ramp(.09f,-.42f,u);
            float b0 = band(v, .51f-.65f*sq(u+.24f)-.17f*u, .098f*a);
            float b1 = band(v, .233f-.31f*sq(u+.28f)-.218f*u, .069f*b);
            return lerp(fur,stripeBlue,.62f*max(b0,b1)*ramp(.09f,.52f,-q.y));
        }
        case Tail: {
            float along = hit.phase;
            float stripe = max({band(along,1.19f,.149f),band(along,1.828f,.16f),band(along,2.407f,.134f)});
            return lerp(fur,pale,stripe*.81f);
        }
        }
        return fur;
    }

    V normal(V p) const {
        constexpr float e=.0015f;
        V x{e,0,0},y{0,e,0},z{0,0,e};
        V n{sample(p+x).distance - sample(p-x).distance,
            sample(p+y).distance - sample(p-y).distance,
            sample(p+z).distance - sample(p-z).distance};
        return simd_length_squared(n) < 1e-14f ? V{0,0,1} : unit(n);
    }

    static constexpr std::array<float,5> probeSteps{.026f,.062f,.125f,.24f,.46f};

    float exposure(V p,V n,Part receiver,float *fixedDistances = nullptr) const {
        // A thigh, chest and back share continuous skin. Sampling that same
        // skin as an occluder would paint a dark halo around its tangent.
        // Keep the real contact shadows from the head, paws and tail.
        bool includeBody = receiver != Trunk;
        float obscured=0, weight=.38f;
        for (float step : probeSteps) {
            const V probe=p+n*step;
            // Only the fixed occluders can be cached. A moving ear also needs
            // the distance back to the skull at its new position.
            float d=sample(probe,includeBody,false,receiver!=Ear).distance;
            if (fixedDistances) *fixedDistances++=d;
            if (receiver==Ear) d=min(d,distance<Head>(probe));
            d=min(d,distance<Ear>(probe));
            obscured+=weight*sat(1.f-d/step);
            weight*=.81f;
        }
        return 1.f-.60f*sat(obscured);
    }

    V shade(V p,V n,V eye,Hit hit) const {
        const V key=unit(V{-.54f,-.49f,1.f});
        const V fill=unit(V{.8f,-.26f,.49f});
        V base=pigment(p,hit);
        float open=exposure(p,n,hit.part);
        float primary=simd_dot(n,key), secondary=simd_dot(n,fill);
        float lighting=.695f+.354f*primary+.126f*secondary+.028f*n.z;
        float rim=std::pow(1.f-sat(simd_dot(n,eye)),2.4f);
        float spec=.12f*std::pow(sat(simd_dot(n,unit(eye+key))),10.f);
        float lightWrap = max(0.f,.5f+.5f*primary);
        V bounce=lerp(rgb(0xB2BFFF),rgb(0xFFE7D3),sat(.5f-.5f*n.z));
        float paleSurface = ramp(.78f,1.f,base.x);
        lighting = std::min(lighting,1.07f-.11f*paleSurface);
        return (base*lighting + (spec+.27f*rim*lightWrap)*(1.f-.81f*paleSurface)*rgb(0xDDE8FF) + bounce*.032f)*open;
    }

};

} // namespace nap

// Render small, antialiased Today images from the exact same physical pose as the Metal scene.
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include "../App/NapModel/NapField.hpp"

using namespace nap;

struct Camera {
    V eye, right, up;
    Camera(float azimuth, float elevation) {
        float a=azimuth*.01745329252f, b=elevation*.01745329252f;
        eye={std::sin(a)*std::cos(b),-std::cos(a)*std::cos(b),std::sin(b)};
        right={std::cos(a),std::sin(a),0};
        up=simd_cross(eye,right);
    }
};

void save(const char* path, int width, int height, std::vector<uint16_t>& data) {
    auto rgbSpace=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    auto buffer=CGDataProviderCreateWithData(nullptr,data.data(),data.size()*sizeof(uint16_t),nullptr);
    auto image=CGImageCreate(width,height,16,64,width*8,rgbSpace,
        static_cast<CGBitmapInfo>(uint32_t(kCGImageAlphaPremultipliedLast) | uint32_t(kCGBitmapByteOrder16Host)),buffer,nullptr,false,kCGRenderingIntentDefault);
    auto url=CFURLCreateFromFileSystemRepresentation(nullptr,(const UInt8*)path,strlen(path),false);
    auto out=CGImageDestinationCreateWithURL(url,CFSTR("public.png"),1,nullptr);
    CGImageDestinationAddImage(out,image,nullptr);
    if (!CGImageDestinationFinalize(out)) std::abort();
    CFRelease(out);
    CFRelease(url);
    CGImageRelease(image);
    CGDataProviderRelease(buffer);
    CGColorSpaceRelease(rgbSpace);
}

void render(const Field& model,const char* path, int width, int height, Camera camera, float span, int aa) {
    std::vector<uint16_t> rgba(width*height*4);
    auto trace = [&](int worker){
        for (int y=worker; y<height; y+=4) for (int x=0; x<width; ++x) {
            V sum{0,0,0};
            int hits=0;
            for (int dy=0;dy<aa;++dy) for(int dx=0;dx<aa;++dx) {
                V p=V{model.cat.posture==1 ? -.037f : -.111f,-.151f,.772f} + camera.eye*3.f
                    + camera.right*((x+(dx+.5f)/aa-width*.5f)*span/width)
                    + camera.up*((height*.5f-y-(dy+.5f)/aa)*span/width);
                float offset=0;
                for (int i=0; i<108 && offset<5.6f; ++i) {
                    const auto hit=model.sample(p);
                    if (hit.distance < .00045f) {
                        sum+=model.shade(p,model.normal(p),camera.eye,hit);
                        ++hits;
                        break;
                    }
                    float step=max(.0002f, hit.distance*.80f);
                    p-=camera.eye*step;
                    offset+=step;
                }
            }
            auto pixel=&rgba[(width*y+x)*4];
            const float size=65535.f/(aa*aa);
            for (int k=0;k<3;++k) pixel[k]=std::lround(min(float(hits),sum[k])*size);
            pixel[3]=std::lround(hits*size);
        }
    };
    std::vector<std::thread> threads;
    for(int w=0;w<4;++w)threads.emplace_back(trace,w);
    for(auto& task:threads)task.join();
    save(path,width,height,rgba);
}

int main(int count, char** args) {
    if (count != 9) {
        std::fprintf(stderr,"Usage: DayOff output.png width height azimuth elevation span samples pose\n");
        return 64;
    }
    int pose = std::atoi(args[8]);
    if (pose < 0 || pose > 2) return 64;
    const Field model(pose);
    render(model, args[1], std::atoi(args[2]), std::atoi(args[3]),
           Camera(std::atof(args[4]),std::atof(args[5])), std::atof(args[6]), std::atoi(args[7]));
}

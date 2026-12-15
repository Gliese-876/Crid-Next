import AppKit
import MetalKit
import SwiftUI

enum NapPose: Int, CaseIterable {
    case curled, tumble, shade

    var image: String {
        switch self {
        case .curled: "DayOff"
        case .tumble: "Tumble"
        case .shade: "Shade"
        }
    }
    var camera: SIMD2<Float> {
        switch self {
        case .curled: SIMD2(18, 22)
        case .tumble: SIMD2(17, 38)
        case .shade: SIMD2(8, 24)
        }
    }
    static func random(except previous: Self? = nil) -> Self {
        allCases.filter { $0 != previous }.randomElement() ?? .curled
    }
}

struct SleepingCatSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pose: NapPose
    @State private var paused = false
    @State private var recenter = 0
    @State private var scene: NapMesh?
    @State private var cache: [NapPose: NapMesh] = [:]
    @State private var loading = false

    init(pose: NapPose = .random()) {
        _pose = State(initialValue: pose)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let scene {
                    NapView(scene: scene, animate: !paused && !reduceMotion, recenter: recenter)
                        .id(scene.pose)
                        .help("Drag to turn the cat. Click to play.")
                } else if let image = NSImage(named: pose.image) {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(width: 224, height: 168)
                        .accessibilityLabel("Sleeping cat")
                }
            }
            .frame(width: 460, height: 326)
            HStack(spacing: 8) {
                Button {
                    pose = .random(except: pose)
                } label: { Label("Change Pose", systemImage: "shuffle") }
                .help("Change Pose").disabled(loading)
                if !reduceMotion, scene != nil {
                    Button { paused.toggle() } label: {
                        Label(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                    }
                    .help(paused ? "Resume" : "Pause")
                }
                Button { recenter += 1 } label: {
                    Label("Reset View", systemImage: "arrow.counterclockwise")
                }
                .help("Reset View").disabled(scene == nil)
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .labelStyle(.iconOnly)
            .controlSize(.large)
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
        }
        .task(id: pose) {
            let requested = pose
            if let ready = cache[requested] {
                scene = ready
                return
            }
            loading = true
            let result = await Task.detached(priority: .userInitiated) { NapMesh(pose: requested) }.value
            guard !Task.isCancelled, requested == pose else { return }
            cache[requested] = result
            scene = result
            loading = false
        }
    }
}

/// Building the mesh and Metal pipeline is independent of the main actor.
/// The immutable buffers live only while the user is in the interactive view.
private final class NapMesh: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    let depth: MTLDepthStencilState
    let vertices: MTLBuffer
    let basis: MTLBuffer
    let fixedDistances: MTLBuffer
    let indices: MTLBuffer
    let indexCount: Int
    let samples: Int
    let pose: NapPose

    init?(pose: NapPose) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let geometry = CridCreateNap(Int32(pose.rawValue))
        defer { CridReleaseNap(geometry) }
        guard let vertexBytes = geometry.vertices, let axes = geometry.basis, let triangles = geometry.indices,
              let probes = geometry.fixedDistances, geometry.distancesPerVertex == 5,
              let vertices = device.makeBuffer(bytes: vertexBytes, length: Int(geometry.vertexCount) * 48, options: .storageModeShared),
              let basis = device.makeBuffer(bytes: axes, length: 64, options: .storageModeShared),
              let fixedDistances = device.makeBuffer(bytes: probes,
                  length: Int(geometry.vertexCount) * Int(geometry.distancesPerVertex) * MemoryLayout<Float>.stride,
                  options: .storageModeShared),
              let indices = device.makeBuffer(bytes: triangles, length: Int(geometry.indexCount) * 4, options: .storageModeShared)
        else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        let samples = device.supportsTextureSampleCount(4) ? 4 : 1
        descriptor.rasterSampleCount = samples
        descriptor.colorAttachments[0].pixelFormat = .rgba16Float
        descriptor.depthAttachmentPixelFormat = .depth32Float
        let settings = MTLDepthStencilDescriptor()
        settings.isDepthWriteEnabled = true
        settings.depthCompareFunction = .less
        guard let depth = device.makeDepthStencilState(descriptor: settings) else { return nil }
        do {
            let library = try device.makeLibrary(source: Self.source, options: nil)
            descriptor.vertexFunction = library.makeFunction(name: "catPose")
            descriptor.fragmentFunction = library.makeFunction(name: "catCoat")
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            #if WINDOW_JOURNEY
            print("Unable to create the cat pipeline", error)
            #endif
            return nil
        }
        self.device = device
        self.queue = queue
        self.vertices = vertices
        self.basis = basis
        self.fixedDistances = fixedDistances
        self.indices = indices
        self.indexCount = Int(geometry.indexCount)
        self.depth = depth
        self.samples = samples
        self.pose = pose
    }

    // The head's local axes are stored with each pose. Draw the small eyelids
    // and whiskers at pixel resolution instead of adding thousands of vertices.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Frame { float4 orbit, motion; };
    struct Basis { float4 origin, lateral, crown, forward; };
    struct Point { float4 p, n, color; };
    struct Vertex {
        float4 position [[position]];
        float3 normal;
        float3 view;
        float3 tint;
        float3 face;
        float4 coat;
        int part [[flat]];
        int tumble [[flat]];
        float ambient;
    };

    float3 headVector(float3 p, constant Basis &axes) {
        return float3(dot(p,axes.lateral.xyz),dot(p,axes.crown.xyz),dot(p,axes.forward.xyz));
    }

    // Match the two rounded shells in NapField. The two ear angles live in
    // the unused fourth components of the pose's origin and lateral axis.
    float coneDistance(float r,float y,float h,float bottom,float tip) {
        float slope=(tip-bottom)/h;
        float t=clamp(y+r*slope*rsqrt(1-slope*slope),0.0f,h);
        return length(float2(r,y-t))-bottom-slope*t;
    }

    float earDistance(float3 p,constant Basis &axes) {
        bool right=p.x>0;
        float h=right ? 0.422f : 0.456f;
        float y=p.y-0.249f, t=y/h;
        float x=abs(p.x)-0.403f-(right ? 0.242f : 0.198f)*t;
        float z=p.z+0.149f+(right ? 0.161f : 0.093f)*t;
        float a=right ? axes.origin.w : axes.lateral.w;
        float b=sqrt(1-a*a);
        float u=b*x-a*z, v=a*x+b*z;
        float shell=coneDistance(length(float2(u,2.16f*v)),y,h,0.373f,0.122f);
        float opening=max(coneDistance(abs(u),y-0.055f,h-0.1f,0.218f,0.081f),0.015f-v);
        return max(0.081f-abs(p.x),shell*0.47f+0.028f*(1-smoothstep(-0.09f,0.022f,opening)));
    }

    float ovalDistance(float3 p, float3 radii) {
        float3 a=p/radii;
        float k=length(a);
        return k*(k-1)/max(0.00001f,length(a/radii));
    }

    float joinDistance(float a,float b,float k) {
        float t=saturate(0.5f+0.5f*(b-a)/k);
        return mix(b,a,t)-k*t*(1-t);
    }

    float skullDistance(float3 p) {
        float head=ovalDistance(p-float3(0,0.022f,-0.041f),float3(0.670f,0.595f,0.657f));
        float cheek=ovalDistance(p-float3(0,-0.20f,0.191f),float3(0.581f,0.37f,0.479f));
        p.x=abs(p.x);
        float muzzle=ovalDistance(p-float3(0.113f,-0.196f,0.568f),float3(0.227f,0.187f,0.201f));
        return joinDistance(joinDistance(head,cheek,0.17f),muzzle,0.094f);
    }

    float bend(float y) { return smoothstep(0.373f,0.772f,y); }
    float earSide(float x) { return x>0 ? 1.0f : -0.45f; }

    // Invert the same deformation that moves the ear vertices. The crown
    // component changes y slightly, so refine the weight in rest space.
    float3 unbend(float3 point,float3 travel) {
        float3 d=travel*earSide(point.x);
        float t=bend(point.y);
        t=bend(point.y-d.y*t);
        t=bend(point.y-d.y*t);
        return point-d*t;
    }

    float movingExposure(float3 q,float3 normal,float3 travel,bool ear,
                         constant Basis &axes,device const float *fixedDistances) {
        constexpr float steps[] = {0.026f,0.062f,0.125f,0.24f,0.46f};
        float shadow=0,weight=0.38f;
        for(int i=0;i<5;i++) {
            float3 probe=q+normal*steps[i];
            float nearest=min(fixedDistances[i],earDistance(unbend(probe,travel),axes));
            if(ear) nearest=min(nearest,skullDistance(probe));
            shadow+=weight*saturate(1-nearest/steps[i]);
            weight*=0.81f;
        }
        return 1-0.60f*saturate(shadow);
    }

    vertex Vertex catPose(uint id [[vertex_id]], device const Point *points [[buffer(0)]],
                          constant Basis &axes [[buffer(1)]], constant Frame &frame [[buffer(2)]],
                          device const float *fixedDistances [[buffer(3)]]) {
        Point item=points[id];
        float3 p=item.p.xyz;
        float3 q=headVector(p-axes.origin.xyz,axes);
        float3 earAxis=axes.lateral.xyz+axes.forward.xyz*0.36f-axes.crown.xyz*0.22f;
        int part=int(item.p.w);
        float3 n=normalize(float3(item.n.xyz));
        float lungs=smoothstep(0.30f,1.4f,p.z)*(1.0f-smoothstep(0.25f,0.84f,abs(p.x-0.035f)));
        if (part <= 2) {
            p.z+=frame.motion.x*lungs;
            p.y+=frame.motion.x*lungs*n.y*0.47f;
        } else if (part==8) {
            float weight=smoothstep(1.55f,2.88f,item.color.w);
            p.z+=frame.motion.z*weight;
            p.y-=frame.motion.z*0.49f*weight;
            n.y-=frame.motion.z*0.27f*weight;
        } else if (part==6) {
            float amplitude=frame.motion.y*earSide(q.x);
            p+=amplitude*bend(q.y)*earAxis;
            // Inverse-transpose of the bend Jacobian, including the anchored root.
            float t=saturate((q.y-0.373f)/0.399f);
            float3 gradient=axes.crown.xyz*(amplitude*6*t*(1-t)/0.399f);
            n=normalize(n-gradient*(dot(n,earAxis)/(1+dot(gradient,earAxis))));
        }
        float ambient=item.n.w;
        if(frame.motion.y!=0 && q.y > -0.10f) {
            float3 receiver=part==6 ? headVector(p-axes.origin.xyz,axes) : q;
            float3 direction=headVector(part==6 ? n : item.n.xyz,axes);
            // Points whose entire probe ray is below the hinge cannot change.
            if(part==6 || receiver.y+max(0.0f,direction.y)*0.46f>0.373f) {
                float3 travel=headVector(earAxis,axes)*frame.motion.y;
                ambient=movingExposure(receiver,direction,travel,part==6,axes,fixedDistances+5*id);
            }
        }
        float a=frame.orbit.x, b=frame.orbit.y;
        float3 eye=float3(sin(a)*cos(b),-cos(a)*cos(b),sin(b));
        float3 right=float3(cos(a),sin(a),0);
        float3 up=cross(eye,right);
        p-=frame.motion.w>0.5f ? float3(-0.243f,-0.09f,0.87f) : float3(-0.111f,-0.151f,0.772f);
        Vertex v;
        v.position=float4(dot(p,right)*frame.orbit.z,dot(p,up)*frame.orbit.w,0.5f-dot(eye,p)/8.0f,1.0f);
        v.normal=n;
        v.view=eye;
        v.tint=item.color.xyz;
        v.face=q;
        v.coat=float4(item.p.xyz,item.color.w);
        v.part=part;
        v.tumble=frame.motion.w>0.5f;
        v.ambient=ambient;
        return v;
    }

    float lineCoverage(float x,float center,float width) {
        float aa=max(fwidth(x-center)*0.66f,0.003f);
        return saturate(width/aa) * (1-smoothstep(width-aa,width+aa,abs(x-center)));
    }

    float3 faceInk(float3 p) {
        float s=abs(p.x), y=p.y, z=p.z;
        float3 cream=float3(1,0.94f,0.86f);
        float split=-0.002f-0.198f*s+0.225f*exp(-pow(s/0.143f,2.0f));
        float3 color=mix(float3(0.373f,0.486f,0.651f),cream,
                         (1-smoothstep(split-0.052f,split+0.045f,y))*smoothstep(0.128f,0.414f,z));
        float f=saturate((y-0.12f)/0.44f);
        float mark=max(lineCoverage(s,0,0.074f*sqrt(f)),lineCoverage(s,0.158f+0.125f*f,0.078f*sqrt(f)));
        color=mix(color,float3(0.643f,0.745f,0.922f),mark*0.82f*smoothstep(-0.15f,0.158f,z)*smoothstep(0.12f,0.16f,y));
        float t=(s-0.315f)/0.173f, taper=max(0.0f,1-t*t);
        float lid=0.017f+0.064f*t*t+0.043f*t, brow=0.036f*taper;
        float front=smoothstep(0.25f,0.32f,z);
        color=mix(color,cream,front*lineCoverage(y,lid+brow+0.025f,brow));
        color=mix(color,float3(0.09f,0.164f,0.278f),front*lineCoverage(y,lid,0.028f*sqrt(taper)));
        for(int i=0;i<2;++i) {
            float u=saturate((s-0.204f)/(0.357f-i*0.028f));
            float arc=-0.104f-0.057f*i+0.104f*u-0.067f*u*u+0.012f*i*u;
            color=mix(color,cream,front*lineCoverage(y,arc,0.014f*sin(3.14159f*u)));
        }
        return color;
    }

    // Markings follow the material coordinates of each surface. A stripe
    // edge is antialiased against the pixel footprint, never the triangle size.
    float3 markings(Vertex v) {
        float3 p=v.coat.xyz;
        float3 fur=float3(95,124,166)/255.0f;
        float3 pale=float3(164,190,235)/255.0f;
        float3 stripe=float3(157,187,232)/255.0f;
        if (v.part==5) return faceInk(v.face);
        if (v.part==6) {
            float aa=max(fwidth(v.coat.w)*0.65f,0.002f);
            return mix(float3(1,0.667f,0.467f),fur,smoothstep(-aa,aa,v.coat.w));
        }
        if (v.part==8) {
            float d=v.coat.w;
            float bars=max(lineCoverage(d,1.19f,0.149f),
                       max(lineCoverage(d,1.828f,0.16f),lineCoverage(d,2.407f,0.134f)));
            return mix(fur,pale,bars*0.81f);
        }
        if (v.part==0 && v.tumble) {
            float s=abs(p.y-0.06f);
            float z=1.38f-p.z;
            float w=smoothstep(0.43f,1.18f,z);
            float t=p.x+0.49f*(p.y-0.04f)*(p.y-0.04f);
            float mark=max(lineCoverage(t,-0.75f,0.109f*w),
                      max(lineCoverage(t,-0.18f,0.132f*w),lineCoverage(t,0.35f,0.105f*w)));
            float belly=(1-smoothstep(0.37f,0.56f,s))*(1-smoothstep(0.53f,0.716f,z));
            float3 cream=float3(1,0.94f,0.86f);
            float3 torso=mix(mix(fur,pale,mark*0.83f),cream,belly);
            return mix(torso,mix(fur,cream,v.tint.b),v.tint.r);
        }
        if (v.part==0) {
            float u=p.x+0.46f*(p.y-0.28f)-0.33f*(1.41f-p.z);
            float w=0.123f*sqrt(smoothstep(-0.24f,0.51f,p.y)*smoothstep(0.77f,1.26f,p.z));
            float bars=max(max(lineCoverage(u,-0.925f,w*0.81f),lineCoverage(u,-0.399f,w)),
                           max(lineCoverage(u,0.137f,w*0.95f),lineCoverage(u,0.617f,w*0.73f)));
            float3 spine=mix(fur,stripe,0.84f*bars);
            float3 q=p-float3(-0.77f,-0.426f,0.725f);
            u=q.x;
            float h=q.z-0.12f*q.y;
            float a=smoothstep(-0.77f,-0.48f,u)*(1-smoothstep(-0.47f,0.28f,u));
            float b=smoothstep(-0.81f,-0.43f,u)*(1-smoothstep(-0.42f,0.09f,u));
            float b0=lineCoverage(h,0.51f-0.65f*(u+0.24f)*(u+0.24f)-0.17f*u,0.098f*a);
            float b1=lineCoverage(h,0.233f-0.31f*(u+0.28f)*(u+0.28f)-0.218f*u,0.069f*b);
            float3 hind=mix(fur,stripe,0.62f*max(b0,b1)*smoothstep(0.09f,0.52f,-q.y));
            float3 bib=mix(float3(1,0.94f,0.86f),fur,smoothstep(0.33f,0.725f,p.z));
            return mix(mix(spine,hind,v.tint.r),bib,v.tint.g);
        }
        return v.tint;
    }

    fragment float4 catCoat(Vertex v [[stage_in]]) {
        float3 n=normalize(v.normal);
        float3 color=markings(v);
        float3 key=normalize(float3(-0.54f,-0.49f,1.0f));
        float3 fill=normalize(float3(0.8f,-0.26f,0.49f));
        float primary=dot(n,key), secondary=dot(n,fill);
        float rim=pow(1-saturate(dot(n,v.view)),2.4f);
        float spec=0.12f*pow(saturate(dot(n,normalize(v.view+key))),10.0f);
        float pale=smoothstep(0.78f,1.0f,color.x);
        float light=min(0.695f+0.354f*primary+0.126f*secondary+0.028f*n.z,1.07f-0.11f*pale);
        float3 bounce=mix(float3(0.698f,0.749f,1),float3(1,0.906f,0.827f),saturate(0.5f-0.5f*n.z));
        float3 result=color*light+float3(0.867f,0.910f,1)*(spec+0.27f*rim*(0.5f+0.5f*primary))*(1-0.81f*pale);
        // The palette is specified in sRGB. Keep its full precision until
        // the final display conversion. A centered, screen-stationary dither
        // below one code value also protects SDR screenshots from contouring.
        float3 srgb = (result+0.032f*bounce)*v.ambient;
        float2 pixel = floor(v.position.xy);
        float noise = fract(52.982f * fract(dot(pixel,float2(0.06711056f,0.00583715f))))-0.5f;
        srgb = saturate(srgb + noise/255.0f);
        float3 linear = select(srgb/12.92f, pow((srgb+0.055f)/1.055f,float3(2.4f)),srgb>0.04045f);
        return float4(linear,1.0f);
    }
    """
}


private struct NapView: NSViewRepresentable {
    let scene: NapMesh
    let animate: Bool
    let recenter: Int

    func makeNSView(context: Context) -> CatViewport {
        CatViewport(scene: scene)
    }

    func updateNSView(_ view: CatViewport, context: Context) {
        view.allowAnimation = animate
        if recenter != view.lastReset {
            view.lastReset = recenter
            view.resetAngle()
        }
        view.updatePlayback()
    }

    static func dismantleNSView(_ view: CatViewport, coordinator: Void) {
        view.allowAnimation = false
        view.isPaused = true
        view.delegate = nil
    }
}

private final class CatViewport: MTKView, MTKViewDelegate {
    let scene: NapMesh
    var allowAnimation = false
    var lastReset = 0
    private var rotation: SIMD2<Float>
    private var initial: NSPoint?
    private var startAngle = SIMD2<Float>.zero
    private var elapsed: Double = 0
    private var start: CFTimeInterval?
    private var touch: Double = -2

    init(scene: NapMesh) {
        self.scene = scene
        rotation = scene.pose.camera
        super.init(frame: .zero, device: scene.device)
        isPaused = true
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        colorPixelFormat = .rgba16Float
        colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        depthStencilPixelFormat = .depth32Float
        sampleCount = scene.samples
        layer?.isOpaque = false
        autoResizeDrawable = false
        enableSetNeedsDisplay = true
        delegate = self
        setAccessibilityElement(true)
        setAccessibilityLabel(String(crid: "Sleeping cat"))
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("A cat scene needs a model") }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        center.removeObserver(self, name: NSWindow.didChangeScreenNotification, object: nil)
        center.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        if let window {
            center.addObserver(self, selector: #selector(updatePlayback),
                               name: NSWindow.didChangeOcclusionStateNotification, object: window)
            center.addObserver(self, selector: #selector(syncDisplay),
                               name: NSWindow.didChangeScreenNotification, object: window)
            center.addObserver(self, selector: #selector(syncDisplay),
                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        }
        syncDisplay()
        updatePlayback()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncDisplay()
    }

    override func layout() {
        super.layout()
        syncDisplay()
    }

    // Use the backing pixels of this particular window, including moves
    // between a standard-density display and a high-refresh Retina screen.
    @objc private func syncDisplay() {
        guard let screen = window?.screen else { return }
        let pixels = convertToBacking(bounds).size
        let target = CGSize(width: pixels.width.rounded(), height: pixels.height.rounded())
        if target.width > 0, target.height > 0, drawableSize != target {
            drawableSize = target
            if isPaused { needsDisplay = true }
        }
        let rate = screen.maximumFramesPerSecond
        if rate > 0, preferredFramesPerSecond != rate { preferredFramesPerSecond = rate }
    }

    private var time: Double { elapsed + (start.map { CACurrentMediaTime() - $0 } ?? 0) }

    override func viewDidHide() {
        super.viewDidHide()
        updatePlayback()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        updatePlayback()
    }

    @objc func updatePlayback() {
        // A settings sheet can remain visible while its parent scene is inactive.
        // Use the Metal view's own window to decide whether frames are needed.
        let running = allowAnimation && (window?.occlusionState.contains(.visible) == true)
            && !isHiddenOrHasHiddenAncestor && window?.isMiniaturized != true
        if running == !isPaused { return }
        if running {
            start = CACurrentMediaTime()
            enableSetNeedsDisplay = false
            isPaused = false
        } else {
            elapsed = time
            start = nil
            isPaused = true
            enableSetNeedsDisplay = true
            needsDisplay = true
        }
    }

    func resetAngle() {
        rotation = scene.pose.camera
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        initial = event.locationInWindow
        startAngle = rotation
    }

    override func mouseDragged(with event: NSEvent) {
        guard let initial else { return }
        let delta = SIMD2(Float(initial.x-event.locationInWindow.x), Float(initial.y-event.locationInWindow.y))
        rotation = startAngle + delta * SIMD2(0.45, 0.32)
        rotation.y = min(80, max(5, rotation.y))
        if isPaused { needsDisplay = true }
    }

    override func mouseUp(with event: NSEvent) {
        if let initial, hypot(event.locationInWindow.x-initial.x, event.locationInWindow.y-initial.y) < 4 {
            if event.clickCount == 2 { resetAngle() }
            else if !isPaused { touch = time }
        }
        self.initial = nil
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: rotation.x -= 12
        case 124: rotation.x += 12
        case 125: rotation.y = max(5, rotation.y-8)
        case 126: rotation.y = min(80, rotation.y+8)
        case 49: if !isPaused { touch = time }
        default: super.keyDown(with: event); return
        }
        if isPaused { needsDisplay = true }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if isPaused { needsDisplay = true }
    }

    func draw(in view: MTKView) {
        guard drawableSize.width > 0, drawableSize.height > 0, let pass = currentRenderPassDescriptor,
              let drawable = currentDrawable, let buffer = scene.queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let instant = time
        let t = Float(instant)
        let tap = Float(instant - touch)
        let radians = rotation * (.pi / 180)
        let aspect = Float(drawableSize.width / drawableSize.height)
        let belly = scene.pose == .tumble
        let reach = abs(sin(radians.x)) * cos(radians.y) + sin(radians.y)
        let span = max(belly ? 5.65 : 4.52, aspect * (belly ? 3.38 + 1.37*reach : 2.92 + 0.72*reach))
        func twitch(_ t: Float, width: Float) -> Float {
            guard t > 0, t < width else { return 0 }
            let phase = t / width
            return pow(sin(phase * .pi), 2) * sin(phase * 2 * .pi)
        }
        let relaxed = 0.5 + 0.5 * sin(t * 1.86 - 0.8)
        let sleepyEar = twitch(t.truncatingRemainder(dividingBy: 7.3) - 3.6, width: 0.47)
        let ear = 0.091*sleepyEar + 0.165*twitch(tap, width: 0.42)
        let wave = max(0, tap - 0.12)
        let tail = (wave < 1.5 ? pow(sin(wave * .pi / 1.5), 2) * (0.175 + 0.073*sin(wave*9)) : 0)
        var uniforms = (
            SIMD4<Float>(radians.x,radians.y,2/span,2*aspect/span),
            SIMD4<Float>(0.037*relaxed,ear,tail,belly ? 1 : 0)
        )
        encoder.setRenderPipelineState(scene.pipeline)
        encoder.setDepthStencilState(scene.depth)
        encoder.setVertexBuffer(scene.vertices, offset: 0, index: 0)
        encoder.setVertexBuffer(scene.basis, offset: 0, index: 1)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout.size(ofValue: uniforms), index: 2)
        encoder.setVertexBuffer(scene.fixedDistances, offset: 0, index: 3)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: scene.indexCount, indexType: .uint32,
                                      indexBuffer: scene.indices, indexBufferOffset: 0)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

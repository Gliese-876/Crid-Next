import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.ColorSpace;
import android.graphics.HardwareBufferRenderer;
import android.graphics.Path;
import android.graphics.RecordingCanvas;
import android.graphics.RenderEffect;
import android.graphics.RenderNode;
import android.graphics.RuntimeShader;
import android.graphics.Shader;
import android.hardware.HardwareBuffer;
import android.hardware.SyncFence;
import android.os.Looper;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

// Offscreen calibration runner for API 34+. Uses the production AGSL with an
// Android RenderEffect and a GPU buffer. No changes to app state or the display.
public class GlassFrame {
    public static void main(String[] args) throws Exception {
        Looper.prepareMainLooper();
        String folder = args[0];
        Bitmap background = BitmapFactory.decodeFile(folder + "/plate.png");
        int width = background.getWidth(), height = background.getHeight();
        int left = Integer.parseInt(args[1]), top = Integer.parseInt(args[2]);
        int w = Integer.parseInt(args[3]), h = Integer.parseInt(args[4]);
        // The public video gives no point scale. Clear uses the original
        // fixture's 80dp assumption; Regular can use the app's 52dp replay.
        float radius = h * .5f, pixel = h / Float.parseFloat(args[11]);
        float scatter = Float.parseFloat(args[6]) * pixel;
        float bevel = Math.min(h * .22f, Float.parseFloat(args[7]) * pixel);
        boolean regular = Float.parseFloat(args[10]) == 1f;
        if (regular) scatter = Math.min(scatter, h * .058f);
        int pad = (int) Math.ceil(bevel * (regular ? 1.5f : 2.5f) + 3f * scatter);

        RuntimeShader shader = new RuntimeShader(new String(Files.readAllBytes(Paths.get(folder, "glass.agsl")), "UTF-8"));
        shader.setFloatUniform("extent", w, h);
        shader.setFloatUniform("origin", 0, 0);
        shader.setFloatUniform("maskAperture", 0);
        shader.setFloatUniform("pad", pad);
        shader.setFloatUniform("radii", radius, radius, radius, radius);
        shader.setFloatUniform("bevel", bevel);
        shader.setFloatUniform("axialDepth", regular ? bevel : Math.min(bevel, h * .15f));
        shader.setFloatUniform("pixel", pixel);
        shader.setFloatUniform("tilt", 0, 0);
        shader.setFloatUniform("finger", w * .5f, h * .5f);
        shader.setFloatUniform("pressure", 0);
        shader.setFloatUniform("nearLight", 0, 0, 1, 0);
        shader.setFloatUniform("pull", 0, 0);
        shader.setFloatUniform("dark", Float.parseFloat(args[5]));
        shader.setFloatUniform("selected", 0);
        shader.setFloatUniform("focus", 0);
        shader.setColorUniform("solidPaper", android.graphics.Color.TRANSPARENT);
        shader.setFloatUniform("tone", Float.parseFloat(args[8]));
        shader.setFloatUniform("adaptation", Float.parseFloat(args[9]));
        shader.setFloatUniform("regular", Float.parseFloat(args[10]));
        shader.setFloatUniform("contrast", 0);
        shader.setFloatUniform("growth", 1);

        RenderNode lens = new RenderNode("lens");
        lens.setPosition(left - pad, top - pad, left + w + pad, top + h + pad);
        RecordingCanvas lc = lens.beginRecording();
        lc.drawBitmap(background, pad - left, pad - top, null);
        lens.endRecording();
        lens.setRenderEffect(RenderEffect.createChainEffect(RenderEffect.createRuntimeShaderEffect(shader, "scene"),
            RenderEffect.createBlurEffect(scatter, scatter, Shader.TileMode.CLAMP)));
        RenderNode root = new RenderNode("frame");
        root.setPosition(0, 0, width, height);
        RecordingCanvas canvas = root.beginRecording();
        canvas.drawBitmap(background, 0, 0, null);
        Path path = new Path();
        path.addRoundRect(left, top, left + w, top + h, radius, radius, Path.Direction.CW);
        canvas.clipPath(path);
        canvas.drawRenderNode(lens);
        root.endRecording();

        ColorSpace space = ColorSpace.get(ColorSpace.Named.SRGB);
        try (HardwareBuffer buffer = HardwareBuffer.create(width, height, HardwareBuffer.RGBA_8888, 1,
                HardwareBuffer.USAGE_GPU_COLOR_OUTPUT | HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE);
             HardwareBufferRenderer gpu = new HardwareBufferRenderer(buffer)) {
            gpu.setContentRoot(root);
            CountDownLatch done = new CountDownLatch(1);
            boolean[] success = new boolean[1];
            gpu.obtainRenderRequest().setColorSpace(space).draw(Runnable::run, result -> {
                try (SyncFence fence = result.getFence()) {
                    success[0] = result.getStatus() == HardwareBufferRenderer.RenderResult.SUCCESS && fence.awaitForever();
                }
                done.countDown();
            });
            if (!done.await(12, TimeUnit.SECONDS)) throw new IOException("GPU timed out");
            if (!success[0]) throw new IOException("GPU rendering failed");
            Bitmap pixels = Bitmap.wrapHardwareBuffer(buffer, space).copy(Bitmap.Config.ARGB_8888, false);
            try (OutputStream out = Files.newOutputStream(Paths.get(folder, "render.png"))) {
                pixels.compress(Bitmap.CompressFormat.PNG, 100, out);
            }
        }
        System.exit(0);
    }
}

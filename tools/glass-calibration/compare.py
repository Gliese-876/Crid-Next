"""Compare the production glass shader to clear and regular glass in Apple's WWDC25 session 219.

Run `python tools/glass-calibration/compare.py --serial emulator-5566` with a
running API 34+ device, Android SDK, JDK, FFmpeg and Python with Pillow,
NumPy and SciPy. Use --video with a local copy of Apple's SD video if desired.
The working files and JSON report are written to tools/local/glass-calibration.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path
from uuid import uuid4

import numpy as np
from PIL import Image
from scipy.interpolate import PchipInterpolator
from scipy.ndimage import gaussian_filter, map_coordinates

TOOLS = Path(__file__).resolve().parents[1]
VIDEO = ("https://devstreaming-cdn.apple.com/videos/wwdc/2025/219/4/"
         "476dabc8-f3bb-4190-8929-4ba7131c939d/downloads/wwdc2025-219_sd.mp4")
Y, X = np.mgrid[:540, :960] + .5


def read_image(path):
    return np.asarray(Image.open(path).convert("RGB"), dtype=float)


def gradient_frame(reference):
    # Reconstruct the hidden smooth background with a cubic interpolant matched
    # to the value and vertical slope just outside the capsule and its shadow.
    qx, qy = abs(X - 468) - 184 + 105, abs(Y - 285)
    depth = 105 - np.hypot(np.maximum(qx, 0), qy)
    smooth = gaussian_filter(reference, (3., 3., 0))
    plate = reference.copy()
    for x in range(960):
        rows = np.flatnonzero(depth[:, x] > -13)
        if not rows.size:
            continue
        lo, hi = rows[0], rows[-1]
        t = (rows - lo)[:, None] / (hi - lo)
        low, high = smooth[lo, x], smooth[hi, x]
        s0 = (low - smooth[lo - 14, x]) / 14
        s1 = (smooth[hi + 14, x] - high) / 14
        plate[rows, x] = low * (2*t**3 - 3*t*t + 1) + high * (3*t*t - 2*t**3) + (
            s0 * (t**3 - 2*t*t + t) + s1 * (t**3 - t*t)) * (hi - lo)

    def report(render):
        error = abs(render - reference)
        regions = {"capsule": depth > 0, "interior": depth > 22, "shoulder": (depth > 3) & (depth <= 22),
                   "rim": (depth >= 0) & (depth <= 3)}
        rgb_mae = {name: round(float(error[mask].mean()), 2) for name, mask in regions.items()}
        peaks = {}
        for name, image in [("reference", reference), ("android", render)]:
            light = (image - plate) @ [.2126, .7152, .0722]
            peaks[name] = {}
            for degrees in [90, 165, 270, 345]:
                angle = np.deg2rad(np.arange(degrees - 3, degrees + 3.1, .5))
                nx, ny = np.cos(angle), np.sin(angle)
                radius = np.linspace(106., 101., 21)[:, None]
                px = 468 + np.sign(nx) * 79 + nx * radius
                py = 285 + ny * radius
                sample = np.median(map_coordinates(light, [py - .5, px - .5], order=1), axis=1)
                peaks[name][degrees] = round(float(sample[np.argmax(abs(sample))]), 2)
        return {"mean_absolute_RGB_0_to_255": rgb_mae, "signed_rim_luma_by_angle": peaks}

    return plate, report


def boundary(image, y):
    chroma = image[y, 370:455, 0] - image[y, 370:455, 2]
    indices = np.flatnonzero((chroma[:-1] > 0) & (chroma[1:] <= 0))
    if not indices.size:
        raise ValueError(f"No yellow/blue crossing at y={y}. Check the input frame.")
    i = indices[0]
    return 370 + i + chroma[i] / (chroma[i] - chroma[i + 1])


def toolbar_frame(reference):
    # Only evaluate the blue patch and the boundary near the straight lower edge.
    # The flower moves and changes lighting. A complete clean photo is unavailable.
    knots = list(range(241, 318, 4)) + list(range(365, 418, 4))
    line = PchipInterpolator(knots, [boundary(reference, y) for y in knots])
    edge = line(np.clip(np.arange(540), knots[0], knots[-1]))
    xs = np.arange(960)

    def shift(row, delta):
        return np.stack([np.interp(xs + delta, xs, channel) for channel in row.T], axis=-1)

    row = np.median([shift(reference[y], edge[y] - 420) for y in range(365, 389)], axis=0)
    plate = np.array([shift(row, 420 - x) for x in edge])

    def samples(image):
        return {"yellow_blue_edge_x_by_y": {y: round(float(boundary(image, y)), 2)
                                            for y in [335, 341, 345, 349, 351, 353, 355]},
                "blue_patch_RGB": image[220:320, 525:550].mean(axis=(0, 1)).round(2).tolist()}

    return plate, lambda render: {name: samples(image) for name, image in
                                  [("estimated_plate", plate), ("reference", reference), ("android", render)]}


def regular_frame(reference):
    # The straight horizontal black/gray boundary is visible on both sides
    # of this capsule. Continue each scanline through it using its neighbours.
    plate = reference.copy()
    start, end = 340, 620
    blend = np.linspace(0, 1, end - start)[None, :, None]
    left = np.median(reference[:, start - 9:start + 10], axis=1)[:, None, :]
    right = np.median(reference[:, end - 9:end + 10], axis=1)[:, None, :]
    plate[:, start:end] = (1 - blend) * left + blend * right

    def probes(image):
        gray = image @ [.2126, .7152, .0722]
        return {name: round(float(np.median(gray[ys, 460:490])), 2)
                for name, ys in [("upper", slice(229, 239)), ("lower", slice(298, 307))]}

    def report(render):
        error = abs(render - reference)
        depth = 54 - np.hypot(np.maximum(abs(X - 480) - 69, 0), Y - 270)
        areas = {"capsule": depth > 0, "rim_0_2px": (depth > 0) & (depth <= 2),
                 "shoulder_2_14px": (depth > 2) & (depth <= 14), "body": depth > 14}
        result = {name: probes(image) for name, image in
                  [("estimated_plate", plate), ("reference", reference), ("android", render)]}
        result["mean_absolute_RGB_0_to_255"] = {name: round(float(error[mask].mean()), 2) for name, mask in areas.items()}
        return result
    return plate, report


def android_sdk():
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    if sdk:
        return Path(sdk)
    line = (TOOLS.parent / "local.properties").read_text().splitlines()
    return Path(next(s for s in line if s.startswith("sdk.dir="))[8:].replace(r"\:", ":").replace(r"\\", "\\"))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--serial", help="ADB serial (optional with only one device connected)")
    parser.add_argument("--video", default=VIDEO)
    parser.add_argument("--regular-height-dp", type=float, default=80,
                        help="assumed camera scale; the app's boundary replay uses a 52dp capsule")
    parser.add_argument("--clear-height-dp", type=float, default=80, help="assumed clear control height in dp")
    parser.add_argument("--regular-holdouts", action="store_true", help="also compare six unseen poses of the moving boundary")
    parser.add_argument("--dune-holdouts", action="store_true", help="register ten dune poses using OpenCV and compare Clear")
    parser.add_argument("--output", type=Path, default=TOOLS / "local/glass-calibration")
    args = parser.parse_args()
    if min(args.clear_height_dp, args.regular_height_dp) <= 0:
        parser.error("Control heights must be positive.")
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)

    sdk = android_sdk()
    adb = [str(sdk / "platform-tools/adb")] + (["-s", args.serial] if args.serial else [])
    def run(*cmd):
        subprocess.run([str(arg) for arg in cmd], check=True, timeout=90)

    jdk = Path(os.environ.get("JAVA_HOME") or TOOLS / "local/jdk-21") / "bin"
    javac = str(jdk / "javac") if jdk.is_dir() else shutil.which("javac")
    java = str(jdk / "java") if jdk.is_dir() else shutil.which("java")
    if not javac or not java:
        parser.error("Set JAVA_HOME to your JDK.")
    platforms = [p for p in sdk.glob("platforms/android-*/android.jar")
                 if re.match(r"android-(\d+)", p.parent.name) and int(re.findall(r"\d+", p.parent.name)[0]) >= 34]
    android = max(platforms, key=lambda p: list(map(int, re.findall(r"\d+", p.parent.name))))
    d8 = max(sdk.glob("build-tools/*/lib/d8.jar"), key=lambda p: list(map(int, re.findall(r"\d+", p.parents[1].name))))
    optics = (TOOLS.parent / "app/src/main/java/cn/crid/next/ui/LiquidGlassOptics.kt").read_text(encoding="utf-8")
    shader = re.search(r'private const val GlassOpticalShader = """(.*?)"""', optics, re.S).group(1)
    def material(profile, dark):
        line = re.search(r"\s" + profile + r"\(([^)]*)\)", optics).group(1)
        values = [float(item.split("=")[-1].strip().removesuffix("f")) for item in line.split(",")]
        scatter, light_tint, bevel, _shadow, *dark_tint = values
        tone = dark_tint[0] if dark and dark_tint else light_tint
        return scatter, bevel, tone, .22 if profile == "Clear" else 0, int(profile == "Regular")
    remote = f"/data/local/tmp/crid-glass-{uuid4().hex}"
    results = {}
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        work = Path(tmp)
        jar = work / "frame.jar"
        (work / "glass.agsl").write_text(shader, encoding="utf-8")
        run(javac, "--release", "8", "-Xlint:-options", "-classpath", android, "-d", work,
            Path(__file__).with_name("GlassFrame.java"))
        run(java, "-cp", d8, "com.android.tools.r8.D8", "--min-api", "34", "--lib", android,
            "--output", jar, work / "GlassFrame.class")
        run(*adb, "shell", "mkdir", remote)
        try:
            run(*adb, "push", work / "glass.agsl", jar, remote + "/")
            run(*adb, "shell", "chmod", "444", remote + "/frame.jar")
            frames = [(158, (284, 180, 368, 210, 1), "Clear", gradient_frame),
                    (166, (243, 194, 471, 163, 0), "Clear", toolbar_frame),
                    (916.65, (357, 216, 246, 108, 0), "Regular", regular_frame),
                    (918.65, (357, 216, 246, 108, 1), "Regular", regular_frame),
                    (921.3, (357, 216, 246, 108, 1), "Regular", regular_frame)]
            if args.regular_holdouts:
                frames.extend((sec, (357, 216, 246, 108, dark), "Regular", regular_frame)
                              for sec, dark in [(915.4, 0), (916.15, 0), (916.8, 0), (919.4, 1), (921.1, 1), (923.2, 0)])
            def compare_frame(label, geometry, profile, plate, report):
                Image.fromarray(plate.round().clip(0, 255).astype("uint8")).save(work / "plate.png")
                run(*adb, "push", work / "plate.png", remote + "/")
                run(*adb, "shell", "CLASSPATH=" + remote + "/frame.jar", "app_process", "/system/bin",
                    "GlassFrame", remote, *geometry, *material(profile, geometry[-1]),
                    args.regular_height_dp if profile == "Regular" else args.clear_height_dp)
                render = out / f"android-{label}.png"
                run(*adb, "pull", remote + "/render.png", render)
                results[label] = report(read_image(render))
            for sec, geometry, profile, prepare in frames:
                frame = out / f"reference-{sec}.jpg"
                run("ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-ss", sec, "-i", args.video,
                    "-vf", "scale=960:540", "-frames:v", 1, frame)
                plate, report = prepare(read_image(frame))
                compare_frame(sec, geometry, profile, plate, report)
            if args.dune_holdouts:
                from dunes import dune_frames
                for label, frame, plate, report in dune_frames(run, args.video, work):
                    Image.fromarray(frame).save(out / f"reference-{label}.png")
                    compare_frame(label, (243, 194, 471, 163, 0), "Clear", plate, report)
        finally:
            run(*adb, "shell", "rm", "-f", *(remote + "/" + f for f in ["frame.jar", "glass.agsl", "plate.png", "render.png"]))
            run(*adb, "shell", "rmdir", remote)
    result = json.dumps(results, indent=2)
    (out / "metrics.json").write_text(result + "\n", encoding="utf-8")
    print(result)


if __name__ == "__main__":
    main()

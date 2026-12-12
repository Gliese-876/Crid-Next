"""Record the production Regular material replaying WWDC25/219's moving boundary.

Requires Python with NumPy, Pillow and SciPy, ffmpeg, adb, and a connected Android
13+ device with both Crid debug and androidTest APKs installed. Example:
    python tools/glass-calibration/replay.py --serial emulator-5566
--video can point to a local copy of Apple's original 960×540 SD movie.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import tempfile
import time
from pathlib import Path
from uuid import uuid4

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from compare import TOOLS, VIDEO


FPS = "30000/1001"
WIDTH, HEIGHT, FRAMES = 472, 202, 216
TEST = "cn.crid.next.ui.GlassBoundaryReplayInstrumentedTest"
PKG = "cn.crid.next"


def run(*args, **kwargs):
    return subprocess.run(list(map(str, args)), check=True, capture_output=True, timeout=90, **kwargs).stdout


def reference_frames(video):
    size = run("ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height",
               "-of", "csv=p=0", video, text=True).strip()
    if size != "960,540":
        raise ValueError("Use Apple's original 960×540 SD download (or omit --video)")
    raw = run("ffmpeg", "-nostdin", "-v", "error", "-ss", 915, "-i", video, "-an", "-vf",
              "format=rgb24,crop=472:202:244:169:exact=1", "-frames:v", FRAMES,
              "-fps_mode", "passthrough", "-pix_fmt", "rgb24", "-f", "rawvideo", "-")
    return np.frombuffer(raw, np.uint8).reshape(FRAMES, HEIGHT, WIDTH, 3)


def plate_samples(reference):
    # Full-frame x=253..259 and 701..707. Both strips lie at least 97 px
    # outside the 246px-wide outline, away from the lens and the nearby shadow.
    return np.stack([np.median(reference[:, :, x-3:x+4], axis=2)
                     for x in (12, 460)], axis=2).astype(np.uint8)


def adb_tools(serial):
    path = shutil.which("adb")
    if not path:
        from compare import android_sdk
        path = str(android_sdk() / "platform-tools" / ("adb.exe" if os.name == "nt" else "adb"))
    return [path, "-s", serial] if serial else [path]


def capture(adb, samples, use_plate, work):
    token = uuid4().hex
    filename = f"glass-plate-{token}.rgb"
    upload = f"/data/local/tmp/{filename}"
    remote = f"/sdcard/glass-replay-{token}.mp4"
    target = work / ("matched.mp4" if use_plate else "baseline.mp4")
    recorder = None
    pid = None

    def stop_recording():
        if recorder is None or recorder.poll() is not None:
            return
        cmdline = subprocess.run([*adb, "shell", "cat", f"/proc/{pid}/cmdline"], capture_output=True, timeout=4)
        if cmdline.returncode == 0 and remote.encode() in cmdline.stdout:
            run(*adb, "shell", "kill", "-2", pid)
        recorder.wait(timeout=38)  # A time-limited recorder also finalizes on its own.

    try:
        if use_plate:
            local = work / filename
            local.write_bytes(samples.tobytes())
            run(*adb, "push", local, upload)
            run(*adb, "shell", "run-as", PKG, "cp", upload, f"cache/{filename}")
        # exec preserves the printed PID. Only signal this invocation's recorder.
        cmd = f"echo $$; exec screenrecord --time-limit 35 --bit-rate 14000000 {remote}"
        recorder = subprocess.Popen([*adb, "shell", cmd], stdout=subprocess.PIPE)
        pid = recorder.stdout.readline().decode().strip()
        if not pid.isdecimal():
            raise RuntimeError("Could not start the device screen recorder")
        time.sleep(.8)
        flags = ["-e", "replayPlate", "true", "-e", "plateFile", filename] if use_plate else []
        result = run(*adb, "shell", "am", "instrument", "-w", "-e", "class", TEST, *flags,
                     f"{PKG}.test/androidx.test.runner.AndroidJUnitRunner", text=True)
        if not re.search(r"OK \(1 tests?\)", result):
            raise RuntimeError(result[-1500:])
        stop_recording()
        run(*adb, "pull", remote, target)
        log = run(*adb, "logcat", "-d", "-s", "GlassAdaptivity:I", text=True)
        boxes = re.findall(r"Replay capsule in window: (\d+),(\d+),(\d+),(\d+)", log)
        if not boxes:
            raise RuntimeError("No capsule geometry in the test log")
        probe = re.findall(r"WWDC boundary replay lower probe .*", log)
        return target, tuple(map(int, boxes[-1])), probe[-1] if probe else ""
    finally:
        try:
            if pid and pid.isdecimal():
                stop_recording()
        finally:
            subprocess.run([*adb, "shell", "rm", "-f", remote], capture_output=True, timeout=8)
            if use_plate:
                subprocess.run([*adb, "shell", "rm", "-f", upload], capture_output=True, timeout=8)
                subprocess.run([*adb, "shell", "run-as", PKG, "rm", "-f", f"cache/{filename}"],
                               capture_output=True, timeout=8)


def device_frames(path, bounds):
    x, y, w, h = bounds
    sx, sy = w / 246, h / 108
    x0, y0 = x + w/2 - 236*sx, y + h/2 - 101*sy
    left, top = int(np.floor(x0)) - 1, int(np.floor(y0)) - 1
    width, height = int(np.ceil(WIDTH*sx)) + 3, int(np.ceil(HEIGHT*sy)) + 3
    vf = f"fps={FPS},format=rgb24,crop={width}:{height}:{left}:{top}:exact=1"
    raw = run("ffmpeg", "-nostdin", "-v", "error", "-i", path, "-vf", vf, "-an", "-pix_fmt",
              "rgb24", "-f", "rawvideo", "-")
    frames = np.frombuffer(raw, np.uint8).reshape(-1, height, width, 3)
    transform = (sx, 0, x0-left, 0, sy, y0-top)
    return np.stack([np.asarray(Image.fromarray(f).transform((WIDTH, HEIGHT), Image.Transform.AFFINE,
                     transform, resample=Image.Resampling.BILINEAR)) for f in frames])


def boundary(frames):
    return (np.median(frames[:, :, 9:16, 1], axis=2) < 55).mean(axis=1)


def align(reference, device):
    a, b = boundary(reference), boundary(device)
    if len(b) < len(a):
        raise RuntimeError("Recording ended before the complete reference sweep")
    offsets = np.lib.stride_tricks.sliding_window_view(b, len(a))
    errors = abs(offsets - a).mean(axis=1)
    start = int(np.argmin(errors))
    if errors[start] > .065:
        raise RuntimeError(f"Could not register the uncovered boundary (mean error {errors[start]:.3f})")
    return device[start:start+len(a)], {
        "start_recording_frame": start,
        "mean_uncovered_edge_error_px": round(float(errors[start])*HEIGHT, 2),
        "alignment": "One time offset fitted to exposed black coverage. No time warping or lens pixels.",
    }


def metrics(reference, device):
    y, x = np.mgrid[:HEIGHT, :WIDTH] + .5
    depth = 54 - np.hypot(np.maximum(abs(x-236) - 69, 0), y-101)
    masks = {"uncovered_bands_excluded_from_input": ((35 <= x) & (x < 53)) | ((417 <= x) & (x < 435)),
             "interior_depth_14px_or_more": depth >= 14, "outer_rim_depth_0_to_3px": (depth >= 0) & (depth < 3),
             "outside_silhouette_0_to_3px": (depth < 0) & (depth >= -3)}
    result = {}
    for name, mask in masks.items():
        residual = device[:, mask].astype(np.float32) - reference[:, mask].astype(np.float32)
        result[name] = {"mean_absolute_RGB_0_to_255": round(float(abs(residual).mean()), 2),
                        "rms_RGB_0_to_255": round(float(np.sqrt(np.mean(residual**2))), 2),
                        "pixels_per_frame": int(mask.sum())}
    return result


def movie(reference, device, release, output):
    panel = Image.new("RGB", (960, 250), "#FAFAFA")
    draw = ImageDraw.Draw(panel)
    try:
        font = ImageFont.truetype("DejaVuSans.ttf", 19)
    except OSError:
        font = ImageFont.load_default(size=19)
    draw.text((10, 8), "Apple  ·  WWDC25", font=font, fill="#191919")
    draw.text((490, 8), f"Crid Next  ·  Android {release}", font=font, fill="#191919")
    with subprocess.Popen(["ffmpeg", "-nostdin", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                           "-s", "960x250", "-r", FPS, "-i", "-", "-an", "-c:v", "libx264", "-crf", "16",
                           "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(output)], stdin=subprocess.PIPE) as encoder:
        for a, b in zip(reference, device):
            panel.paste(Image.fromarray(a), (4, 43))
            panel.paste(Image.fromarray(b), (484, 43))
            encoder.stdin.write(panel.tobytes())
        encoder.stdin.close()
        if encoder.wait(timeout=30):
            raise RuntimeError("Could not encode the comparison")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--video", default=VIDEO)
    parser.add_argument("--serial")
    parser.add_argument("--baseline-report", type=Path,
                        help="Compare the matched scene with a previous material rendered by this script")
    parser.add_argument("--output", type=Path, default=TOOLS / "local/glass-calibration/replay")
    args = parser.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    reference = reference_frames(args.video)
    inputs = plate_samples(reference)
    adb = adb_tools(args.serial)
    release = run(*adb, "shell", "getprop", "ro.build.version.release", text=True).strip()
    report = {"source": VIDEO, "source_format": "SD 960×540 SDR", "start_seconds": 915, "fps": FPS,
              "frames": FRAMES, "samples": "Median RGB in x=253..259 and 701..707 for each y=169..370",
              "android_release": release, "comparisons": {}}
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        work = Path(tmp)
        for name in ["flat_grey_baseline", "matched_gradient"]:
            matched = name == "matched_gradient"
            path, bounds, probe = capture(adb, inputs, matched, work)
            render, alignment = align(reference, device_frames(path, bounds))
            report["comparisons"][name] = {"capsule_xywh": bounds, "probe": probe, **alignment,
                                            "spatial_error": metrics(reference, render)}
            if matched:
                movie(reference, render, release, work/"comparison.mp4")
        results = report["comparisons"]
        report["change_in_RGB_MAE_matched_minus_flat"] = {
            name: round(values["mean_absolute_RGB_0_to_255"] -
                        results["flat_grey_baseline"]["spatial_error"][name]["mean_absolute_RGB_0_to_255"], 2)
            for name, values in results["matched_gradient"]["spatial_error"].items()
        }
        if args.baseline_report:
            prior = json.loads(args.baseline_report.read_text(encoding="utf-8"))
            if (prior["source"], prior["fps"], prior["frames"]) != (VIDEO, FPS, FRAMES):
                raise ValueError("Baseline must use the same video, frame rate and number of frames")
            old = prior["comparisons"]["matched_gradient"]["spatial_error"]
            report["change_in_matched_RGB_MAE_vs_prior_material"] = {
                key: round(value["mean_absolute_RGB_0_to_255"] - old[key]["mean_absolute_RGB_0_to_255"], 2)
                for key, value in results["matched_gradient"]["spatial_error"].items()
            }
        (work/"metrics.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        (work/"comparison.mp4").replace(out/"comparison.mp4")
        (work/"metrics.json").replace(out/"metrics.json")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()

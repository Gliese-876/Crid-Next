"""Measure light/dark adaptation in the original 960×540 WWDC25 session 219 SD video.

Run python tools/glass-calibration/adaptivity.py with FFmpeg, NumPy, SciPy and Pillow.
--video accepts a local copy. --output saves the JSON in addition to printing it.
The shots measure a cast shadow, a material on moving content and the ink drawn above it.
"""
import argparse
import json
import math
import subprocess
from pathlib import Path

import numpy as np
from scipy.ndimage import binary_dilation, map_coordinates

from compare import VIDEO


FPS = 30000 / 1001


def clip(video, start, seconds, crop):
    x, y, w, h = crop
    raw = subprocess.run([
        "ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-ss", str(start),
        "-i", video, "-t", str(seconds), "-vf", f"crop={w}:{h}:{x}:{y}", "-an",
        "-fps_mode", "passthrough", "-pix_fmt", "gray", "-f", "rawvideo", "pipe:1",
    ], capture_output=True, check=True).stdout
    frames = np.frombuffer(raw, np.uint8).reshape(-1, h, w)
    times = (math.ceil(start * FPS) + np.arange(len(frames))) / FPS
    return times, frames


def capsule(video):
    times, frames = clip(video, 915, 9.15, (280, 184, 400, 176))
    # Locate the horizontal boundary to the left of the capsule and project it through
    # the silhouette. At full SD size its bounds are x=357..603 and y=216..324.
    outside = np.median(frames[:, :, 24:40], axis=2) < 50
    boundary = 184 + np.where(np.any(outside, axis=1), np.argmax(outside, axis=1), 176)
    y, x = np.mgrid[216:324, 357:603] + .5
    capsule_y = y[np.maximum(abs(x - 480) - 69, 0)**2 + (y - 270)**2 <= 54**2]
    black_coverage = np.array([np.mean(capsule_y >= edge) for edge in boundary])

    # The lower probe is already over black before the switch and stays over black
    # throughout the darkening interval. This separates the palette fade from refraction.
    lower = np.median(frames[:, 114:123, 180:210], axis=(1, 2))
    light = np.median(lower[(times > 916.45) & (times < 916.80)])
    dark = np.median(lower[(times > 918.5) & (times < 918.9)])
    if light - dark < 80:
        raise ValueError("Missing the isolated capsule transition. Check the SD video source.")
    fraction = (light - lower) / (light - dark)
    fades = {}
    for level in (.05, .10, .50, .90, .95):
        index = np.flatnonzero((times > 916.7) & (fraction >= level))[0]
        fades[f"{level:.0%}"] = {
            "time_s": round(times[index], 3), "black_coverage": round(black_coverage[index], 3),
        }
    history = {}
    for coverage in (.35, .50, .70):
        pair = []
        for enter, leave in [(916.1, 917.6), (920.85, 921.8)]:
            candidates = np.flatnonzero((times >= enter) & (times <= leave))
            i = candidates[np.argmin(abs(black_coverage[candidates] - coverage))]
            pair.append({"time_s": round(times[i], 3), "black_coverage": round(black_coverage[i], 3),
                         "lower_probe_Y": float(lower[i])})
        history[f"{coverage:.0%}"] = {"dark_field_entering": pair[0], "dark_field_leaving": pair[1]}
    return {"held_black_probe_light_and_dark_Y": [float(light), float(dark)],
            "darkening": fades, "matched_backdrop": history}


def shadows(video):
    report = {}
    for second, top, bottom, scene in [(707, 190, 353, "blank"), (712, 185, 358, "over_text")]:
        _, frames = clip(video, second, .04, (0, 0, 960, 540))
        frame = frames[0]
        profile = {}
        # Probe outside the bottom edge where the paper remains blank in both frames.
        # The far right of the same row supplies its unshadowed brightness.
        for depth in (.04, .22, .55):
            y = round(bottom + (bottom - top) * depth)
            receiver = np.median(frame[y - 1:y + 2, 410:540])
            paper = np.median(frame[y - 1:y + 2, 850:940])
            profile[f"{depth:.0%}"] = round(float(1 - receiver / paper), 4)
        report[scene] = {"time_s": second, "attenuation_by_distance_in_capsule_heights": profile}
    return report


def glyphs(video):
    times, frames = clip(video, 942, 6.6, (205, 295, 550, 190))
    # Camera keyframes (video seconds, reply x, compose x, reply y) register the
    # zoomed phone. The independently framed compose button is a fourth control.
    keys = np.array([
        [942.008, 329, 639, 399], [943.009, 326, 643, 395], [944.143, 321, 647, 388],
        [944.510, 319, 649, 386], [946.012, 312, 657, 377], [947.013, 307, 662, 371],
        [948.147, 303, 667, 365], [948.514, 301, 668, 363],
    ])
    left, right, top = [np.interp(times, keys[:, 0], column) for column in keys[:, 1:].T]
    scale = (right - left) / 330
    reference = frames[np.argmin(abs(times - 944.510))]
    report = {}
    mixed_frame = np.argmin(abs(times - 943.009))
    for name, cx, cy in [("reply", 319, 386), ("folder", 369, 386),
                         ("trash", 421, 385), ("compose", 649, 385)]:
        y, x = np.mgrid[cy-17:cy+18, cx-17:cx+18]
        template = reference[y - 295, x - 205]
        ink = template < 80
        ring = binary_dilation(ink, iterations=2) & (template > 175)
        if not ink.any() or not ring.any():
            raise ValueError(f"No reference strokes for {name}. Check the SD video source.")
        selected = ink | ring
        dx, dy = x[selected] - 319, y[selected] - 386
        ink_values = []
        ring_values = []
        for i, frame in enumerate(frames):
            pixels = map_coordinates(frame, (top[i] + dy * scale[i] - 295,
                                             left[i] + dx * scale[i] - 205), order=1)
            ink_values.append(np.median(pixels[ink[selected]]))
            ring_values.append(np.median(pixels[ring[selected]]))
        signal = np.subtract(ink_values, ring_values)
        # The unobscured photo above each glyph provides a visible neighbourhood
        # sample. The video does not include a pristine plate directly under the ink.
        u = round(left[mixed_frame] + (cx - 319) * scale[mixed_frame] - 205)
        v = round(top[mixed_frame] - 32 * scale[mixed_frame] - 295)
        adjacent = frames[mixed_frame, v-3:v+4, u-5:u+6]
        transitions = {}
        for direction, pre, interval, post in [
            ("light_to_dark_ink", (942.81, 943.17), (943.20, 944.19), (944.16, 944.48)),
            ("dark_to_light_ink", (946.18, 946.53), (946.60, 948.26), (948.10, 948.35)),
        ]:
            lo = np.median(signal[(times >= pre[0]) & (times <= pre[1])])
            hi = np.median(signal[(times >= post[0]) & (times <= post[1])])
            if lo * hi >= 0:
                raise ValueError(f"Missing the {name} polarity reversal in {interval}.")
            frames_in_change = np.flatnonzero((times >= interval[0]) & (times <= interval[1]))
            changes = signal[frames_in_change]
            progress = (changes - lo) / (hi - lo)
            t10, t90 = [times[frames_in_change[np.flatnonzero(progress >= p)[0]]] for p in (.1, .9)]
            crossing = frames_in_change[np.flatnonzero(changes * hi > 0)[0]]
            transitions[direction] = {
                "polarity_crossing_s": round(times[crossing], 3),
                "contrast_10_to_90_s": [round(t10, 3), round(t90, 3)],
                "frames_either_side_of_crossing": [
                    {"time_s": round(times[j], 3), "ink_Y": ink_values[j], "surround_Y": ring_values[j]}
                    for j in range(crossing - 1, crossing + 2)
                ],
            }
        report[name] = {"adjacent_photo_Y_at_943_009_s": float(np.median(adjacent)),
                        "ink_minus_surround_at_943_009_s": round(signal[mixed_frame], 1), **transitions}
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--video", default=VIDEO)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    report = json.dumps({"reference": VIDEO, "frame_duration_ms": round(1000 / FPS, 3),
                         "shadow": shadows(args.video), "capsule": capsule(args.video),
                         "toolbar_ink": glyphs(args.video)}, indent=2)
    print(report)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(report + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()

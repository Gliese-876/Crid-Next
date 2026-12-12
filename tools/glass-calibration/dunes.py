"""Clean-plate reconstruction for the moving dunes behind the WWDC25/219 toolbar."""
import warnings

import numpy as np


def dune_frames(run, video, work):
    # The dune moves ~293 px behind a stationary 163 px-high lens. Earlier and
    # later frames expose the source under the rim, unlike a still photograph.
    import cv2
    from PIL import Image

    run("ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-ss", 163.4, "-i", video,
        "-t", 6.3, "-an", "-vf", "fps=12", work / "dune-%03d.png")
    poses = (37, 40, 43, 46, 49, 52, 55, 58, 61, 64)
    sources = (36, 37, 38, 40, 42, 43, 46, 49, 52, 55, 58, 61, 63, 64, 65)
    images = {i: np.asarray(Image.open(work / f"dune-{i:03d}.png").convert("RGB")) for i in sources}
    # Finish registration using only points well outside the glass and shadow.
    mask = np.full((540, 960), 255, np.uint8)
    covered = np.s_[180:371, 228:729]
    lens = np.s_[194:357, 243:714]
    mask[covered] = 0
    sift = cv2.SIFT_create(nfeatures=3000, contrastThreshold=.007)
    features = {i: sift.detectAndCompute(im, mask) for i, im in images.items()}
    matcher = cv2.BFMatcher()
    cv2.setRNGSeed(7)
    y, x = np.mgrid[:163, :471] + .5
    depth = 81.5 - np.hypot(np.maximum(abs(x - 235.5) - 154, 0), y - 81.5)
    # The three black icons remain at fixed locations in every exposure.
    glyph = np.maximum.reduce([im[lens].max(axis=2) for im in images.values()]) < 40
    ink = cv2.dilate(glyph.astype(np.uint8), np.ones((5, 5), np.uint8)) > 0

    for pose in poses:
        target = images[pose]
        points, descriptors = features[pose]
        plates, errors = [], []
        for i in sources:
            if i == pose:
                continue
            src_points, src_descriptors = features[i]
            matches = [a for a, b in matcher.knnMatch(src_descriptors, descriptors, k=2)
                       if a.distance < .73 * b.distance]
            if len(matches) < 12:
                continue
            src = np.float32([src_points[m.queryIdx].pt for m in matches])
            dst = np.float32([points[m.trainIdx].pt for m in matches])
            matrix, inliers = cv2.estimateAffinePartial2D(src, dst, ransacReprojThreshold=1.3)
            if matrix is None or np.count_nonzero(inliers) < 12:
                continue
            warped = cv2.warpAffine(images[i].astype(np.float32), matrix, (960, 540))
            visible = cv2.warpAffine(mask, matrix, (960, 540)) == 255
            overlap = visible & (mask != 0)
            error = float(abs(warped[overlap] - target[overlap]).mean())
            if error > 2.5:
                continue
            patch = warped[covered].copy()
            patch[~visible[covered]] = np.nan
            plates.append(patch)
            errors.append(error)
        if len(plates) < 2:
            raise ValueError(f"No independent source views for dune pose {pose}")
        with warnings.catch_warnings():
            warnings.filterwarnings("ignore", message="All-NaN slice encountered")
            estimate = np.nanmedian(plates, axis=0)
        plate = target.astype(np.float32)
        plate[covered] = np.where(np.isfinite(estimate), estimate, plate[covered])
        coverage = np.zeros(mask.shape, dtype=bool)
        coverage[covered] = np.isfinite(np.array(plates)[..., 0]).sum(axis=0) >= 2
        valid = coverage[lens] & ~ink
        def report(render):
            delta = abs(render[lens] - target[lens])
            regions = {"full": depth > 0, "rim": (depth >= 0) & (depth < 3),
                       "shoulder": (depth >= 3) & (depth < 35), "body": depth >= 35}
            return {"source_poses": len(plates), "registered_exterior_rgb_mae": round(float(np.mean(errors)), 3),
                    "verified_lens_fraction": round(float(coverage[lens][depth > 0].mean()), 3),
                    "rgb_mae_excluding_icons": {k: round(float(delta[v & valid].mean()), 3) for k, v in regions.items()}}
        yield f"dune-{pose:03d}", target, plate, report

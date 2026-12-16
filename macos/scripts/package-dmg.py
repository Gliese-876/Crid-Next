#!/usr/bin/env python3
"""Build and verify three macOS disk images in an isolated release directory."""
from pathlib import Path
import json
import os
import plistlib
import subprocess
import sys
import tempfile


MAC = Path(__file__).resolve().parents[1]
ARCHITECTURES = {"arm64": {"arm64"}, "x86_64": {"x86_64"}, "universal": {"arm64", "x86_64"}}
SNAPSHOT = "/Library/Application Support/Crid Next Widget/"


def check(condition, message):
    if not condition:
        raise ValueError(message)


def verify_app(app, flavor, version, build):
    subprocess.run(["codesign", "--verify", "--all-architectures", "--deep", "--strict", app], check=True)
    plugins = app / "Contents/PlugIns"
    widget = plugins / f"CridNextWidgets-{build}.appex"
    check(list(plugins.glob("*.appex")) == [widget], "Expected one widget extension for this build")
    metadata = widget / "Contents/Resources/Metadata.appintents/extract.actionsdata"
    check(metadata.is_file() and metadata.stat().st_size > 0, "Missing widget configuration metadata")
    for bundle, identifier, permission, path in (
        (app, "cn.crid.next.macos", "read-write", SNAPSHOT),
        (widget, "cn.crid.next.macos.widgets", "read-only", SNAPSHOT + "active.json"),
    ):
        contents = bundle / "Contents"
        info = plistlib.loads((contents / "Info.plist").read_bytes())
        for field, expected in (("CFBundleIdentifier", identifier), ("CFBundleShortVersionString", version),
                                ("CFBundleVersion", build), ("LSMinimumSystemVersion", "26.0"),
                                ("CridNextLocalWidgetSnapshot", SNAPSHOT + "active.json")):
            check(info.get(field) == expected, f"Unexpected {field} in {identifier}")
        binary = contents / "MacOS" / info["CFBundleExecutable"]
        check(os.access(binary, os.X_OK), f"Missing executable in {identifier}")
        archs = subprocess.check_output(["xcrun", "lipo", "-archs", binary], text=True).split()
        check(set(archs) == ARCHITECTURES[flavor], f"Unexpected architecture in {identifier}")
        for arch in archs:
            raw = subprocess.check_output(["codesign", "-d", "--arch", arch, "--entitlements", "-", "--xml", bundle],
                                          stderr=subprocess.DEVNULL)
            rights = plistlib.loads(raw)
            scopes = {k: v for k, v in rights.items() if ".temporary-exception." in k}
            required = "com.apple.security.temporary-exception.files.home-relative-path." + permission
            check(rights.get("com.apple.security.app-sandbox") is True and scopes == {required: [path]},
                  f"Incorrect sandbox or widget access in {identifier} ({arch})")
    check((app / "Contents/Resources/LICENSE").read_bytes() == (MAC.parent / "LICENSE").read_bytes(),
          "Missing or incorrect project license")
    size = 0
    for item in app.rglob("*"):
        check(not item.is_symlink(), "Unexpected symlink inside application")
        if item.is_file():
            data = item.read_bytes()
            check(b"/Users/" not in data and b"/private/var/folders/" not in data,
                  f"Build machine path in {item.name}")
            size += len(data)
    return size


def create_image(app, destination, flavor, version, build):
    check(not destination.exists(), f"Refusing to overwrite {destination}")
    original_size = verify_app(app, flavor, version, build)
    with tempfile.TemporaryDirectory(dir=app.parent) as work:
        source, mount = Path(work) / "files", Path(work) / "mounted"
        source.mkdir()
        mount.mkdir()
        subprocess.run(["ditto", "--norsrc", "--noextattr", "--noacl", app, source / app.name], check=True)
        (source / "Applications").symlink_to("/Applications")
        subprocess.run(["diskutil", "image", "create", "from", "--format", "UDZO",
                        "--volumeName", f"Crid Next {version} {flavor}", source, destination], check=True)
        subprocess.run(["hdiutil", "verify", "-quiet", destination], check=True)
        subprocess.run(["diskutil", "image", "attach", "--readOnly", "--nobrowse",
                        "--mountPoint", mount, destination], check=True)
        check(mount.is_mount(), "The image was not mounted at the expected location")
        try:
            check(os.readlink(mount / "Applications") == "/Applications", "Invalid Applications shortcut")
            check(verify_app(mount / app.name, flavor, version, build) == original_size,
                  "Mounted application size differs")
            subprocess.run(["diff", "-qr", app, mount / app.name], check=True)
        finally:
            subprocess.run(["diskutil", "eject", mount], check=True)
    return {"file": destination.name, "architectures": sorted(ARCHITECTURES[flavor]),
            "bundleBytes": original_size}


def main(output, version, build, report):
    if sys.platform != "darwin":
        raise SystemExit("Building macOS disk images requires macOS.")
    os.umask(0o022)
    images = []
    with tempfile.TemporaryDirectory(dir=output.parent, prefix="mac-bundles-") as work:
        subprocess.run(["bash", MAC / "scripts/build-local.sh", "--all-architectures", work], check=True)
        for flavor in ARCHITECTURES:
            destination = output / f"Crid-Next-{version}-macOS-{flavor}.dmg"
            images.append(create_image(Path(work) / flavor / "Crid Next.app", destination, flavor, version, build))
    report.write_text(json.dumps({"minimumSystemVersion": "26.0", "bundleId": "cn.crid.next.macos",
                                  "signature": "ad-hoc", "notarized": False, "images": images}, indent=2) + "\n")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        raise SystemExit("Usage: package-dmg.py OUTPUT VERSION BUILD REPORT_JSON")
    main(Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3], Path(sys.argv[4]).resolve())

#!/usr/bin/env python3
"""Build isolated Android candidates or verify externally signed copies. Never uploads files."""

import argparse
from datetime import datetime, timezone
from hashlib import file_digest
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import xml.etree.ElementTree as ET
from zipfile import BadZipFile, ZipFile

ROOT = Path(__file__).resolve().parents[1]
ARTIFACTS = ROOT / "artifacts"
PIN = Path("gradle/release-certificate.sha256")
TASKS = [":app:assembleRelease", ":app:bundleRelease", ":app:lintRelease",
         ":app:testReleaseUnitTest", ":core:test"]
NOTICES = "app/src/main/assets/licenses/THIRD_PARTY_NOTICES.txt"
COPIES = ("LICENSE", "LICENSING.md", "docs/REBUILDING.md", NOTICES, "third_party/jxl-2.6.12-complete-sources.zip")
ABIS = {"armeabi-v7a": (1, 40), "arm64-v8a": (2, 183), "x86": (1, 3), "x86_64": (2, 62)}
SIGNATURE = re.compile(r"META-INF/(?:MANIFEST\.MF|[^/]+\.(?:SF|RSA|DSA|EC))", re.I)


def require(ok, message):
    if not ok:
        raise ValueError(message)


def output(*cmd):
    return subprocess.check_output(cmd, cwd=ROOT, text=True).strip()


def digest(path):
    with path.open("rb") as stream:
        return file_digest(stream, "sha256").hexdigest()


def source(root, revision):
    if not revision:
        require(not output("git", "status", "--porcelain"), "Commit changes or select a commit explicitly.")
    commit = output("git", "rev-parse", "--verify", "--end-of-options", (revision or "HEAD") + "^{commit}")
    files = output("git", "ls-tree", "-rz", "--name-only", commit).split("\0")
    for path in files:
        require(not (path.startswith(("tools/local/", "tests/private/")) or
                     path.lower().endswith((".jks", ".keystore", ".p12", ".pfx", ".dpapi")) or
                     Path(path).name.startswith(".env") and Path(path).name != ".env.example"),
                "The commit contains a private build file.")
    archive = root.parent / "source.zip"
    subprocess.run(["git", "archive", "--format=zip", "-o", archive, commit], cwd=ROOT, check=True)
    with ZipFile(archive) as tree:
        require(tree.comment == commit.encode(), "Unexpected source commit.")
        tree.extractall(root)
    pin = (ROOT / PIN).read_text().strip().lower()
    require(re.fullmatch("[a-f0-9]{64}", pin) and (root / PIN).read_text().strip().lower() == pin,
            "The checkout and the selected source must contain the same registered certificate.")
    build = (root / "app/build.gradle.kts").read_text()
    config = {}
    for name in ("applicationId", "versionName", "versionCode", "minSdk", "targetSdk"):
        values = re.findall(r'^\s*' + name + r'\s*=\s*("[A-Za-z0-9_.-]+"|\d+)\s*$', build, re.M)
        require(len(values) == 1, f"Expected one literal {name} in app/build.gradle.kts.")
        config[name] = json.loads(values[0])
    require(re.fullmatch(r"\d+\.\d+\.\d+(?:[-.][A-Za-z0-9]+)*", config["versionName"]), "Invalid version.")
    return commit, archive, pin, config


def gradle(root, offline, tasks):
    cmd = ["sh", "./gradlew", "--no-daemon", "--no-configuration-cache", "--console=plain", "--max-workers=2"]
    if offline:
        cmd.append("--offline")
    subprocess.run(cmd + tasks, cwd=root, check=True)


def build_unsigned(root, offline):
    # A clean checkout and an isolated output directory prevent accidentally packaging stale files.
    gradle(root, offline, TASKS)
    results = []
    for suite, folder in (("coreJvm", "core/build/test-results/test"),
                          ("appReleaseJvm", "app/build/test-results/testReleaseUnitTest")):
        reports = [ET.parse(path).getroot() for path in (root / folder).glob("TEST-*.xml")]
        counts = {key: sum(int(r.get(key, "0")) for r in reports)
                  for key in ("tests", "failures", "errors", "skipped")}
        require(counts["tests"] > counts["skipped"] and not (counts["failures"] or counts["errors"]),
                f"Missing or failed {suite} results.")
        results.append({"suite": suite, **counts})
    issues = ET.parse(root / "app/build/reports/lint-results-release.xml").findall("issue")
    require(all(i.get("severity") not in ("Error", "Fatal") for i in issues), "Release lint failed.")
    return {"testResults": results, "lintWarnings": sum(i.get("severity") == "Warning" for i in issues)}


def verify_identity(tool, file, config):
    info = output(tool, "dump", "badging", file)
    package = "package: name='{applicationId}' versionCode='{versionCode}' versionName='{versionName}'".format(**config)
    require(info.startswith(package) and f"minSdkVersion:'{config['minSdk']}'" in info and
            f"targetSdkVersion:'{config['targetSdk']}'" in info, f"Unexpected package, version or SDK in {file.name}.")
    tree = output(tool, "dump", "xmltree", "--file", "AndroidManifest.xml", file)
    for line in tree.splitlines():
        if re.search(r"android:(debuggable|testOnly)\(", line):
            require(re.search(r"=false(?:\s|$)", line), f"Unsafe application flag in {file.name}.")


def payload(path):
    """Compare actual contents, ignoring ZIP order, timestamps, alignment and JAR signing records."""
    with ZipFile(path) as archive:
        require(len(archive.namelist()) == len(set(archive.namelist())), f"Duplicate entry in {path.name}.")
        result = {}
        for entry in archive.infolist():
            if not entry.is_dir() and not SIGNATURE.fullmatch(entry.filename):
                with archive.open(entry) as stream:
                    result[entry.filename] = file_digest(stream, "sha256").hexdigest()
        return result


def inspect_pair(tools, apk, aab, mapping, root, config):
    output(tools / "zipalign", "-c", "-P", "16", "4", apk)
    verify_identity(tools / "aapt2", apk, config)
    # AAPT2 reads the bundle's protobuf format if the manifest and resource table
    # are at the root of the ZIP, just as they are in a compiled resources package.
    proto = root.parent / "bundle-manifest.zip"
    with ZipFile(aab) as bundle, ZipFile(proto, "w") as manifest:
        for name in ("base/manifest/AndroidManifest.xml", "base/resources.pb"):
            manifest.writestr(Path(name).name, bundle.read(name))
    verify_identity(tools / "aapt2", proto, config)
    app, bundle = payload(apk), payload(aab)
    # Use the asset name from the selected --commit, including older MIT releases.
    project_license = "PROJECT_LICENSE.txt"
    if (root / NOTICES).with_name(project_license).is_file():
        old_key = "assets/licenses/MIT.txt"
        require(old_key not in app and "base/" + old_key not in bundle, "Stale MIT.txt in release.")
    else:
        project_license = "MIT.txt"
    for name, filename in ((project_license, "LICENSE"), ("THIRD_PARTY_NOTICES.txt", NOTICES)):
        key = "assets/licenses/" + name
        require(bundle.get("base/" + key) == app.get(key) == digest(root / filename), f"License mismatch: {name}.")
    dex = {k: h for k, h in app.items() if k.endswith(".dex")}
    require(dex and dex == {k.removeprefix("base/dex/"): h for k, h in bundle.items() if k.endswith(".dex")},
            "The APK and bundle have different compiled code.")
    require(mapping.stat().st_size and digest(mapping) == bundle["BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map"],
            "The R8 mapping does not match the bundle.")
    libs = sorted(k for k in app if k.startswith("lib/") and k.endswith(".so"))
    require({k.split("/")[1] for k in libs} == ABIS.keys(), "Unexpected native architectures.")
    require({"base/" + k: app[k] for k in libs} == {k: h for k, h in bundle.items() if k.endswith(".so")},
            "The APK and bundle have different libraries.")
    with ZipFile(apk) as package:
        for path in libs:
            elf_class, machine = ABIS[path.split("/")[1]]
            with package.open(path) as stream:
                data = stream.read(20)
            require(data[:6] == b"\x7fELF" + bytes([elf_class, 1]) and
                    data[18:20] == machine.to_bytes(2, "little"), f"Incorrect ELF architecture in {path}.")
    return {"apk": libs, "aab": ["base/" + k for k in libs]}


def verify_apk_signature(tools, apk, pin):
    info = output(tools / "apksigner", "verify", "--verbose", "--print-certs", apk)
    fingerprints = re.findall(r"certificate sha-256 digest: ([a-f0-9]{64})", info.lower())
    require("Number of signers: 1" in info.splitlines() and set(fingerprints) == {pin},
            "The APK signer does not match the registered certificate.")


def verify_signatures(tools, apk, aab, pin):
    verify_apk_signature(tools, apk, pin)
    # A partially signed JAR can also yield "jar verified", so check every entry.
    subprocess.run(["java", ROOT / "tools/VerifyBundle.java", aab, pin], check=True)


def architecture_apks(root, stage, tools, universal, signed_input, pin, offline):
    # Resource shrinking produces multiple resource tables for ABI builds. AGP
    # needs the bundle invocation to finish before enabling that split.
    gradle(root, offline, ["-PcridSplitApks=true", ":app:assembleRelease"])
    outputs = root / "app/build/outputs"
    folder = outputs / "apk/release"
    common = payload(universal)
    require(payload(folder / "app-universal-release-unsigned.apk") == common,
            "The split build changed the universal APK.")
    require(digest(outputs / "mapping/release/mapping.txt") == digest(stage / "r8-mapping.txt"),
            "The split build produced a different R8 mapping.")
    variants = {}
    for abi in ABIS:
        original = folder / f"app-{abi}-release-unsigned.apk"
        name = universal.stem.removesuffix("-unsigned") + "-" + abi
        dest = stage / (name + (".apk" if signed_input else "-unsigned.apk"))
        expected = {k: v for k, v in common.items() if not k.startswith("lib/") or k.startswith(f"lib/{abi}/")}
        require(payload(original) == expected, f"Unexpected content for {abi}.")
        if signed_input:
            shutil.copyfile(signed_input.with_stem(signed_input.stem + "-" + abi), dest)
            verify_apk_signature(tools, dest, pin)
            require(payload(dest) == expected, f"Signed package differs from {abi} build.")
        else:
            shutil.copyfile(original, dest)
        output(tools / "zipalign", "-c", "-P", "16", "4", dest)
        variants[abi] = dest.name
    return variants


def manifest(stage, details, signed):
    files = [{"name": file.name, "bytes": file.stat().st_size, "sha256": digest(file)}
             for file in sorted(stage.iterdir())]
    path = stage / ("manifest.json" if signed else "UNSIGNED.json")
    path.write_text(json.dumps({**details, "files": files}, indent=2) + "\n")
    checksums = "".join(f"{file['sha256']}  {file['name']}\n" for file in files)
    (stage / "SHA256SUMS").write_text(checksums + f"{digest(path)}  {path.name}\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--prepare-unsigned", action="store_true", help="Prepare private unsigned inputs only")
    mode.add_argument("--finalize", nargs=2, type=Path, metavar=("SIGNED_APK", "SIGNED_AAB"),
                      help="Verify both signatures and compare every payload entry with a clean build")
    parser.add_argument("--commit", help="Build this Git commit, ignoring working tree edits (default: clean HEAD)")
    parser.add_argument("--offline", action="store_true", help="Use Gradle's existing dependency cache")
    parser.add_argument("--split-apks", action="store_true",
                        help="Also build per-ABI APKs. For signed.apk supply signed-<abi>.apk beside it.")
    parser.add_argument("--macos", action="store_true",
                        help="During finalization, include arm64, Intel and universal macOS disk images")
    args = parser.parse_args()
    if args.macos and (not args.finalize or sys.platform != "darwin"):
        parser.error("--macos requires --finalize on macOS")
    for key in list(os.environ):
        if key.startswith("CRID_RELEASE_"):
            del os.environ[key]
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    require(sdk and os.environ.get("JAVA_HOME"), "Set JAVA_HOME and ANDROID_HOME.")
    os.environ["PATH"] = str(Path(os.environ["JAVA_HOME"]) / "bin") + os.pathsep + os.environ["PATH"]
    builds = [d for d in (Path(sdk) / "build-tools").iterdir() if re.fullmatch(r"\d+\.\d+\.\d+", d.name)]
    require(builds, "Android SDK Build Tools are missing.")
    tools = max(builds, key=lambda d: tuple(map(int, d.name.split(".")))).resolve()
    signed = bool(args.finalize)
    parent = ARTIFACTS / ("releases" if signed else "unsigned")
    ARTIFACTS.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=ARTIFACTS, prefix=".staging-") as workspace:
        root, stage = Path(workspace) / "source", Path(workspace) / "files"
        stage.mkdir()
        commit, archive, pin, config = source(root, args.commit)
        tag = "v" + config["versionName"]
        destination = parent / (tag if signed else f"{tag}-{commit[:12]}")
        require(not destination.exists(), f"Refusing to overwrite {destination}.")
        prefix = "Crid-Next-" + config["versionName"]
        name = prefix if signed else prefix + "-unsigned"
        apk, aab = stage / (name + ".apk"), stage / (name + ".aab")
        if signed:
            if output("git", "tag", "-l", tag):
                require(output("git", "rev-parse", f"refs/tags/{tag}^{{commit}}") == commit,
                        "Tag already points elsewhere.")
            for src, dest in zip(args.finalize, (apk, aab)):
                shutil.copyfile(src, dest)
            verify_signatures(tools, apk, aab, pin)
        print(f"Building {commit} from its source archive.", flush=True)
        results = build_unsigned(root, args.offline)
        build = root / "app/build/outputs"
        for original, dest in ((build / "apk/release/app-release-unsigned.apk", apk),
                               (build / "bundle/release/app-release.aab", aab)):
            if signed:
                require(payload(original) == payload(dest), f"{dest.name} differs from this source. Sign the matching candidate.")
            else:
                shutil.copyfile(original, dest)
        mapping = stage / "r8-mapping.txt"
        shutil.copyfile(build / "mapping/release/mapping.txt", mapping)
        libraries = inspect_pair(tools, apk, aab, mapping, root, config)
        if args.split_apks:
            results["architectureApks"] = architecture_apks(
                root, stage, tools, apk, args.finalize[0] if signed else None, pin, args.offline)
        if args.macos:
            package = root / "macos/scripts/package-dmg.py"
            summary = root.parent / "macos.json"
            subprocess.run([sys.executable, package, stage, config["versionName"],
                            str(config["versionCode"]), summary], cwd=root, check=True)
            results["macOS"] = json.loads(summary.read_text())
        archive.rename(stage / (prefix + "-source.zip"))
        for path in COPIES:
            shutil.copy(root / path, stage)
        manifest(stage, {
            "schemaVersion": 1, **config, "sourceCommit": commit, "sourceDirty": False,
            "buildType": "release", "signed": signed, "certificateSha256": pin if signed else None,
            "builtAtUtc": datetime.now(timezone.utc).isoformat(), "nativeAbis": sorted(ABIS),
            "nativeLibraries": libraries, "buildTasks": TASKS, **results, "testsSkipped": False,
            "instrumentationTestsRun": False,
        }, signed)
        parent.mkdir(exist_ok=True)
        stage.rename(destination)
    print("Verified signed release" if signed else "UNSIGNED — do not distribute", destination)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, BadZipFile, ET.ParseError, subprocess.CalledProcessError) as error:
        sys.exit(f"Release stopped. {error}")

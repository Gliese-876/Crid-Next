# Android build and JExcelAPI relinking guide

This guide covers Android application package (APK) builds and relinking Crid Next with a modified spreadsheet reader. The [Mac guide](../macos/README.md) covers the Swift application and its widgets. Run the commands from the root of the source tree.

## 1. Release and source identification

For a published build, download the matching source ZIP and `manifest.json` from the same release page. Verify the source ZIP against `SHA256SUMS` before extracting it. You can also check out the tag in a separate clone and compare the commit with `sourceCommit` in the manifest.

| Release | Matching source | Commit |
| --- | --- | --- |
| [2.3.3](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.3.3) | `Crid-Next-2.3.3-source.zip` | See `sourceCommit` in the [release manifest](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/manifest.json). |
| [2.3.2](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.3.2) | `Crid-Next-2.3.2-source.zip` | See `sourceCommit` in the [release manifest](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.2/manifest.json). |
| [2.3.1](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.3.1) | `Crid-Next-2.3.1-source.zip` | See `sourceCommit` in the [release manifest](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.1/manifest.json). |
| [2.3.0](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.3.0) | `Crid-Next-2.3.0-source.zip` | See `sourceCommit` in the [release manifest](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.0/manifest.json). |
| [2.2.0](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.2.0) | `Crid-Next-2.2.0-source.zip` | See `sourceCommit` in the [release manifest](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/manifest.json). |
| [2.1.0](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.1.0) | `Crid-Next-2.1.0-source.zip` | `f3e84b72c0768f2043e2fd3b41c8b00487028d47` |
| [2.0.0](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.0.0) | `Crid-Next-2.0.0-source.zip` | `ffec2a9b7fa6dd97a9484f8fbeba79c6769b56e0` |

The main branch may change after a release, so use the tag or the commit recorded in the manifest. Version 2.3.3 requires Android 13 or later. For Android 12, use 2.1.0.

## 2. Standard Android build

Use Java Development Kit (JDK) 21. Set `JAVA_HOME` to the JDK and `ANDROID_HOME` to a local Android software development kit with Platform 37, Build Tools 37 and Platform Tools. Put the JDK’s `bin` and Android’s `platform-tools` on your command search path. The repository includes a Gradle wrapper. First use requires access to the configured dependency repositories.

The Gradle wrapper runs the local tests and builds a debug package. On macOS and Linux, use the following command.

```sh
sh ./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug
```

On Windows, run the equivalent command in PowerShell.

```powershell
./tools/build.ps1 -Task ':core:test', ':app:testDebugUnitTest', ':app:assembleDebug'
```

The debug output is `app/build/outputs/apk/debug/app-debug.apk`. If the build fails before compilation, check the selected JDK, the Android SDK path and the installed SDK platforms. Use offline mode only after the wrapper and all dependencies are cached.

### Architecture-specific Android packages

The default build produces one universal APK. To reproduce the [per-architecture APKs](https://developer.android.com/build/configure-apk-splits), invoke the release assembly task separately from the Android App Bundle (AAB) task. Building both in split mode can cause the bundle tool to receive multiple resource tables.

```sh
sh ./gradlew :app:bundleRelease
sh ./gradlew -PcridSplitApks=true :app:assembleRelease
```

Release packages share the same application ID, version and compiled code. Each architecture-specific APK includes only the native libraries for its target. See the [release procedure](发布流程.md) for signed package verification and Mac disk images.

## 3. Replacement library compilation

JExcelAPI 2.6.12 reads binary Excel workbooks in the Android app. Its [complete source ZIP](../third_party/jxl-2.6.12-complete-sources.zip) includes the original build files, resources and generated lexer. The following portable recipe uses Python 3 and the JDK. It does not require a lexer generator or Log4j.

In a fresh source tree, extract the archive into an empty directory. Keep any existing edits to that library in a separate directory.

```sh
python3 -m zipfile -e third_party/jxl-2.6.12-complete-sources.zip tools/local/jxl-rebuild
```

Edit the Java files below `tools/local/jxl-rebuild/jexcelapi/src` if desired. Save this script as `tools/local/build_jxl.py`. It selects the default SimpleLogger backend and skips the optional Log4j implementation and two alternate templates.

```python
from pathlib import Path
import os
import subprocess
import tempfile

work = Path("tools/local/jxl-rebuild").resolve()
source = work / "jexcelapi"
jdk = Path(os.environ["JAVA_HOME"]) / "bin"
skip = {"Log4JLogger.java", "Log4jLoggerName.java", "SimpleLoggerName.java"}
files = sorted(p for p in (source / "src").rglob("*.java") if p.name not in skip)
if not files:
    raise SystemExit("Extract the complete JExcelAPI archive first")

with tempfile.TemporaryDirectory(dir=work) as tmp:
    output = Path(tmp) / "classes"
    output.mkdir()
    args = Path(tmp) / "sources.txt"
    args.write_text("".join(f'"{p.as_posix()}"\n' for p in files), encoding="utf-8")
    subprocess.run([str(jdk / "javac"), "--release", "8", "-encoding",
                    "ISO-8859-1", "-d", str(output), "@" + str(args)], check=True)
    subprocess.run([str(jdk / "jar"), "--create", "--file", str(work / "jxl-custom.jar"),
                    "-C", str(output), ".", "-C", str(source / "resources"), "."], check=True)
```

Run the saved script from the repository root. If Windows exposes Python as `py`, substitute `py -3` for `python3` in both commands.

```sh
python3 tools/local/build_jxl.py
```

## 4. Relinking and verification

In [core/build.gradle.kts](../core/build.gradle.kts), replace the **entire** `net.sourceforge.jexcelapi:jxl:2.6.12` dependency, including its nested exclusion, with this line.

```kotlin
implementation(files(rootProject.file("tools/local/jxl-rebuild/jxl-custom.jar")))
```

Repeat the debug build from step 2. Run the binary spreadsheet tests and import one of the [public fixtures](../tests/README.md). The replacement must provide the methods used by the reader, or you must adapt the reader to the modified API.

To exercise optimization, run the release tasks. Without release signing configuration the output is `app/build/outputs/apk/release/app-release-unsigned.apk`. You can sign it with your own certificate.

```sh
sh ./gradlew :core:test :app:testReleaseUnitTest :app:assembleRelease
```

```powershell
./tools/build.ps1 -Task ':core:test', ':app:testReleaseUnitTest', ':app:assembleRelease'
```

## 5. Installation and data preservation

Use a separate emulator for a test build. For side-by-side use with the official app, give the test build a unique `applicationId` in [app/build.gradle.kts](../app/build.gradle.kts) **before building**. For example, use `cn.crid.next.relinked`. Rebuild, then install the signed debug package.

```sh
adb install app/build/outputs/apk/debug/app-debug.apk
```

Android checks the signing identity when updating an existing application. If the signatures differ, export the original timetable as JSON before considering an uninstall. Images and PDF files cannot restore courses. See [Android app signing](https://developer.android.com/studio/publish/app-signing).

## Distribution materials

You may modify the combined work for your own use and reverse engineer it to debug those changes. JExcelAPI retains the GNU Lesser General Public License version 2.1 or later. See [section 6](../third_party/licenses/LGPL-2.1-or-later.txt) and [licensing scope](../LICENSING.md).

When redistributing under the project’s source and relinking approach, provide matching application sources, the JExcelAPI sources including any changes, applicable licenses, the full third-party notices and the instructions required to rebuild and relink. Make them available at the same download location as the binaries. Files in `tools/local/` are ignored by Git. If your build depends on a local replacement, include its corresponding sources and adjust the build instructions before distribution.

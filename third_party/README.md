# JExcelAPI source inventory and verification

Crid Next for Android uses JExcelAPI 2.6.12 for binary Excel workbooks. The [complete source archive](jxl-2.6.12-complete-sources.zip) contains the code and resources required to rebuild the reader. The [Maven source archive](jxl-2.6.12-sources.jar) provides a reference for verifying the Java source files.

## Archive contents and checksums

The complete archive preserves 458 Java files, seven resource files, seven build files and `COPYING.LESSER` from the [upstream distribution](https://sourceforge.net/projects/jexcelapi/files/jexcelapi/2.6.12/jexcelapi_2_6_12.zip/download). Its Java sources match the [Maven Central artifact](https://repo.maven.apache.org/maven2/net/sourceforge/jexcelapi/jxl/2.6.12/jxl-2.6.12-sources.jar) byte for byte. It includes the generated lexer and its inputs. Precompiled libraries, sample workbooks, generated documentation and editor backups were omitted.

| File | SHA-256 |
| --- | --- |
| `jxl-2.6.12-complete-sources.zip` | `821c09fd3853f57c39b4a9e4681c201a601d3c3253a227dcf398a7ccfa5f8522` |
| `jxl-2.6.12-sources.jar` | `c541035d7ea51a5fc4834793c64c7d818f03051dc0ff81842f5a46fc2ef43b90` |
| Upstream `jexcelapi_2_6_12.zip` | `f1bc5fd1bcc085c2e83b64d2c906cc12adf9a1290b030088cacbc9ab9f1366a1` |

From the repository root on macOS, check the two bundled files with the following command. On Linux, use `sha256sum` with the same file paths.

```sh
shasum -a 256 third_party/jxl-2.6.12-complete-sources.zip third_party/jxl-2.6.12-sources.jar
```

## Replacement and redistribution

The [rebuilding guide](../docs/REBUILDING.md) describes how to compile the library, configure Gradle to use the replacement and verify the resulting Android package. The Mac app uses a [separate reader](../macos/Import/BiffTimetable.swift).

The [license directory](licenses/) contains the applicable texts. The [root index](../THIRD_PARTY_NOTICES.txt) identifies the components, while the [file packaged with Android](../app/src/main/assets/licenses/THIRD_PARTY_NOTICES.txt) includes the full texts. Use that full file for release downloads. Keep the corresponding source, build instructions and notices accessible alongside the matching binaries. See [licensing scope](../LICENSING.md) and the [release checklist](../docs/发布流程.md).

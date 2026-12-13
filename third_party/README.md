# Third-party source inventory

Use the [complete JExcelAPI archive](jxl-2.6.12-complete-sources.zip) to rebuild the spreadsheet reader. The smaller set of files in the [Maven source JAR](jxl-2.6.12-sources.jar) is useful for checking Java source provenance. Both files contain upstream sources for version 2.6.12.

## Verify the source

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

## Replace or redistribute the library

Follow [REBUILDING.md](../docs/REBUILDING.md) to compile the sources and select the replacement JAR in Gradle. The Android app uses JExcelAPI for binary Excel input. The Mac app has a [separate reader](../macos/Import/BiffTimetable.swift).

The [license directory](licenses/) contains the applicable texts. The [root index](../THIRD_PARTY_NOTICES.txt) identifies the components, while the [file packaged with Android](../app/src/main/assets/licenses/THIRD_PARTY_NOTICES.txt) includes the full texts. Use that full file for release downloads. Keep the corresponding source, build instructions and notices accessible alongside the matching binaries. See [licensing scope](../LICENSING.md) and the [release checklist](../docs/发布流程.md).

# Timetable computation benchmarks

[Contributing](../../CONTRIBUTING.md) · [Device checks](../../docs/验证.md) · [Workloads](CoreBenchmark.kt) · [Windows runner](../performance.ps1)

Use this benchmark to compare scheduling, card creation, import previews and reminder planning on a desktop Java virtual machine (JVM). Measure scrolling, cold starts and process memory on the target device.

## Baseline and environment

Start with the public commit [`1102ab9`](https://github.com/Gliese-876/Crid-Next/commit/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4) for changes based on the exam-aware model. The script’s default, `d2b0fe3`, belongs to the private development history. A source ZIP lacks the Git objects needed to export a baseline.

The script runs on Windows with PowerShell 7. Install Java Development Kit 21 at `tools/local/jdk-21` so the runner can find `bin/java.exe`. Run a [normal Android build](../../docs/REBUILDING.md) first to populate the Gradle cache under `%USERPROFILE%\.gradle`. The runner reads exact dependency versions from that cache, including the Kotlin 2.3.0 compiler.

## Output equivalence

From the repository root, use separate output folders for the regular workloads and the two single-day probes. The runner compiles the baseline from Git and the current sources from your working directory, including uncommitted changes.

```powershell
./tools/performance.ps1 -BaselineRef 1102ab9 -VerifyOnly -OutputDirectory artifacts/check-core
./tools/performance.ps1 -BaselineRef 1102ab9 -VerifyOnly -SingleDayProbe -OutputDirectory artifacts/check-day
```

The regular run compares five SHA-256 digests, including a fixed-seed set of 128 card projections. The second run checks a dense day and a date outside the semester. A mismatch stops the comparison. Review the baseline and candidate process logs before interpreting the timing results.

For example, comparing `v2.1.0` with `1102ab9` changes the `import_merge_conflicts` digest because the benchmark hashes the text of the entire preview. The newer model includes `isExam=false` even for ordinary courses. A separate check that excluded this field reproduced the older digest for the fixture. Keep the original check intact and choose a baseline with the same model for timing.

## Measurement procedure

Close CPU-intensive tasks and keep the power mode unchanged. Use fresh directories so earlier runs remain available.

```powershell
./tools/performance.ps1 -BaselineRef 1102ab9 -Forks 3 -Warmups 8 -Samples 9 -OutputDirectory artifacts/measure-core
./tools/performance.ps1 -BaselineRef 1102ab9 -SingleDayProbe -OutputDirectory artifacts/measure-day
```

| Workload | What one operation covers |
| --- | --- |
| Schedule | Resolve 112 days for 500 courses and 3,000 lessons. Index construction is included. |
| Display | Turn 112 days of precomputed occurrences into cards for 120 courses. |
| Import | Preview a merge involving 180 courses, including duplicate detection, time conflicts and warnings. |
| Reminders | Build a snapshot for 120 courses, with up to 64 distinct alarm times. |
| Single-day probes | Resolve one day of the dense timetable or return early outside the semester. |

**The scheduling comparison uses different calling patterns.** The baseline calls the public daily entry point for each date. The current adapter prepares an index once and reuses it for the entire batch. Even with identical code on both sides, that difference can change the timing. To attribute a change to a particular commit, compare like-for-like callers or use the single-day probe for that path.

## Results and limitations

- `metadata.json` identifies the environment and options. `source-hashes.json` records each source file, including the generated adapters. Check these files when reproducing a result.
- Compare `verified-output-digests.json` with the per-process logs. The runner writes `samples.csv` and `summary.json` only for timed runs.
- The summary reports median time and allocated bytes per operation. The default run alternates version order across three fresh processes per variant. Each process warms up before taking nine samples. The short probes use extra warm-ups and larger batches.
- Allocation counts represent temporary bytes allocated on the measuring thread. A value of `-1` means the runtime could not supply the counter. For retained memory and frame times, follow the [device measurement procedure](../../docs/验证.md). On Android, record main-window frame counts separately from total process rendering, particularly for Liquid Glass.

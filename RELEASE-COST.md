# Release cost on macOS arm64

26 December 2026. Measurements use local Blood 0.0.22 with compiler identity `60b984f1a807462acb6afda8313a07696fb4ae5354935d6f07b6cdc82f347a12`. The compiler was held fixed.

## Where the memory goes

| Release target | Wall time | Peak RSS | Checking | Emission |
|---|---:|---:|---:|---:|
| Empty entry point with Board dependencies | 0.90 s | 581 MiB | 0.13 s | 0.04 s |
| New Rain CRUD app with one model | 8.69 s | 2,957 MiB | 3.66 s | 1.37 s |
| New Rain web app with the same model | 10.43 s | 4,380 MiB | 4.53 s | 1.95 s |
| Board | 8.38 s | 4,407 MiB | 5.00 s | 1.53 s |

Each row is one `blood --json --self-profile build --release -o OUT` with a fresh app store, installed dependencies and a sealed standard library. Shared machine caches were available. Board reused 266 emission units and missed 12, while the new web app reused 52 and missed 226. Compare memory and workload size cautiously. These times include different amounts of cached work.

The empty control used Board's package and lock files with a main function returning zero. The one-model web app already reached nearly all of Board's peak. The compiler reports about 1 GiB of growth during closure preparation for Board and reaches 3.7 GiB at that stage. Rain's web runtime substantially increases the workload. Board-specific routes add little to the peak in this sample. These measurements cannot attribute exact bytes to individual runtime features.

## Release workflow

The previous workflow could build a preview for the audit and then invoke the compiler again for packaging. The new workflow builds once and passes the candidate through the audit, configured browser suite and two SQLite migrations. It verifies the digest before publication. Local verification still uses the preview cache.

In an initial run the old workflow took 32.26 s and the new workflow took 27.45 s. The old workflow spent 2.11 s on graph discovery versus 2 ms in the second run. A repeat with matched graph caches took 28.68 s and 4,403 MiB before, then 28.14 s and 4,416 MiB after. Both ran all 71 Board tests, passed 44 audit scenarios and produced identical executables. This is one matched pair, insufficient to establish a speedup or a memory change. A clean package passed verification. Changing CSS or replacing the nested verification digest caused rejection.

For reproduction use two copies of the same app with the same dependencies, generated deployment files and graph cache. Start each with no app store or preview binary. Run `/usr/bin/time -l rain release` in each with the corresponding Rain CLI. Compare the receipts, including test counts, per-stage timings and binary hashes. Always check the package from a separate directory with only the binary, receipt and assets. The receipt requires a trusted source.

## Remaining work

Peak compiler memory remains open. To measure a smaller runtime, isolate one optional feature at a time in a disposable app and test the effects on both reachability and application behavior. Keep existing storage, worker, database and debugging capabilities intact for deployed apps. These local results do not establish PostgreSQL recovery, remote deployment, x64 performance or independent agent task outcomes.

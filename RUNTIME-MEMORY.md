# Board server memory

These measurements cover a running macOS arm64 server. The [compiler benchmark](RELEASE-COST.md) describes a different process and predates the optional runtime features.

| Board build | Executable | Idle RSS | RSS after requests |
|---|---:|---:|---:|
| Previous full build | 12,047,025 bytes | 15.09 MiB | 15.92 MiB |
| SQLite default with size optimization | 7,127,861 bytes | 12.05–12.16 MiB | 12.23–12.34 MiB |

The comparison used a lean run, a full run and a second lean run. Each started with a separate freshly migrated SQLite database, registration closed, production mode and loopback HTTP. RSS was sampled with macOS ps on the server PID, excluding the browser, compiler, client and database files. After a warm-up GET, 100 batches of 16 concurrent requests fetched the root document and three static assets. All responses returned HTTP 200. The last sample was taken 2.5 seconds after closing the clients. This short test does not predict memory at sustained load or with a populated database.

The authenticated two-session Chrome test also exercised registration, login, live ticket updates and authorization. The size-optimized server reached about 35 MiB in a sampled development-mode run. Password hashing alone requests 19 MiB of Argon2id memory. The server can retain pages after authentication. Neither reducing the listener limit nor trimming the heap after each password hash reliably lowered retained memory, so neither change shipped.

The optional capabilities are selected at generation time. Never reduce password hashing costs to match the idle RSS. Measure the deployment under representative concurrency, including uploads if enabled.

## Bounded private file responses

Run [scripts/bench-file-responses.sh](scripts/bench-file-responses.sh) (optional cap argument in MiB, default `2`) to exercise a 64 MiB private file on disk behind Rain's `web_allowed` / `web_action` policy and Blood's `http.serve_file` (`index: .None`, `cache_control: .Some("private, no-store")`).

Measurements on macOS arm64 (release `--opt z` binary, fresh SQLite database, loopback HTTP, 64 × 1 MiB authenticated byte-range requests across 16 concurrent readers followed by 16 mid-stream client TCP destroys after ~64 KiB):

| Metric | `max_buffered_bytes = 2 MiB` | `max_buffered_bytes = 16 MiB` (Blood default) |
|---|---:|---:|
| Idle RSS | 8.03 MiB | 8.00 MiB |
| Post-auth RSS (2 Argon2id signups) | 27.61 MiB | 27.38 MiB |
| Peak / settled RSS (1.5 s after burst) | 66.78 MiB | 90.48 MiB |
| Open file descriptors (idle / peak / settled) | 13 / 13 / 13 | 13 / 13 / 13 |
| Range latency p50 / p95 / max (1 MiB, 16 readers) | 7.14 / 13.96 / 14.34 ms | 8.74 / 13.29 / 13.85 ms |
| Disconnect trial range / received before destroy | 2 MiB / 62 KiB avg (64 KiB max) | 8 MiB / 65 KiB avg (64 KiB max) |
| Post-disconnect 1 MiB range probe | 0.82 ms | 0.55 ms |

Access and ceiling checks in both runs returned `401` (anonymous), `403` (outsider), `413` (un-ranged 64 MiB GET), and `413` (range exceeding `max_buffered_bytes`).

Key findings:
- **Zero FD leaks and fast disconnect recovery**: Open descriptors stayed flat at 13 across 64 concurrent range reads and 16 abrupt TCP destroys, and the server answered the next range request in under 1 ms.
- **Peak memory scales with `max_buffered_bytes` and concurrency**: Blood 0.0.25 `http.serve_file` buffers the selected range via `StaticReply.into_response` before writing to the socket (even when the peer disconnects after 64 KiB), and the allocator retains pages after bursts. Lowering `max_buffered_bytes` from 16 MiB to 2 MiB reduced peak/settled RSS from 90.48 MiB to 66.78 MiB with identical latency.
- **Layer boundary**: Keep access policy in Rain (`web_allowed` + trusted-root `web_action`), set a tight `max_buffered_bytes` per route alongside `RAIN_HTTP_LIMIT` / dedicated transfer listeners for large private files, and leave true chunked streaming / early read cancellation on disconnect in Blood HTTP.

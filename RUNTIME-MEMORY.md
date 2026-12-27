# Board server memory

These measurements cover a running macOS arm64 server. The [compiler benchmark](RELEASE-COST.md) describes a different process and predates the optional runtime features.

| Board build | Executable | Idle RSS | RSS after requests |
|---|---:|---:|---:|
| Previous full build | 12,047,025 bytes | 15.09 MiB | 15.92 MiB |
| SQLite default with size optimization | 7,127,861 bytes | 12.05–12.16 MiB | 12.23–12.34 MiB |

The comparison used a lean run, a full run and a second lean run. Each started with a separate freshly migrated SQLite database, registration closed, production mode and loopback HTTP. RSS was sampled with macOS ps on the server PID, excluding the browser, compiler, client and database files. After a warm-up GET, 100 batches of 16 concurrent requests fetched the root document and three static assets. All responses returned HTTP 200. The last sample was taken 2.5 seconds after closing the clients. This short test does not predict memory at sustained load or with a populated database.

The authenticated two-session Chrome test also exercised registration, login, live ticket updates and authorization. The size-optimized server reached about 35 MiB in a sampled development-mode run. Password hashing alone requests 19 MiB of Argon2id memory. The server can retain pages after authentication. Neither reducing the listener limit nor trimming the heap after each password hash reliably lowered retained memory, so neither change shipped.

The optional capabilities are selected at generation time. Never reduce password hashing costs to match the idle RSS. Measure the deployment under representative concurrency, including uploads if enabled.

# Operating Rain 0.0.7

Run `rain deploy --check` and `rain release` in a trusted checkout. Keep the asset manifest and verification receipt with the binary. Compare packaged assets before serving traffic. Use Node 24 for module checks. Import `/assets/rain.js` from your browser entry point and run `rain verify --fix` to regenerate it from the public client. Full web verification runs asset checks and isolated route audits. A configured `tests/browser.mjs` receives the app binary path and must exit nonzero on failure. Check the browser status when handing off.

## Development

Run these from a generated web project. Back up existing data first.

```sh
rain inspect
rain test --json
rain dev
```

`rain dev` applies migrations, serves http://127.0.0.1:3000, processes up to eight jobs per tick on the web loop, and watches `.rain`, `web.json` and user `.blood` files via Blood's first-party `pkg/watch` (ignoring `.blood/`, `.git/`, `rain.db*` and generated `rain_*.blood` files). When a view or contract file changes, it recompiles views, rebuilds `.blood/rain-dev`, and restarts the child server cleanly; build errors are reported to stderr without stopping the watcher so the next save retries automatically. Pass `rain dev --no-watch` for single-process execution without file watching (useful in CI or supervisors). Both schedules and retries use the same database tables as release workers. For deliberate stepping, run `rain migrate` and `rain serve` instead. In another terminal use `rain jobs schedules`, `rain jobs tick`, `rain jobs list` and `rain jobs run`. The last command claims at most one due job. Check the returned ID (zero means idle) and completed flag.

## Rate limiting

Generated web apps include Blood's first-party `pkg/ratelimit` (pure GCRA, zero capabilities) behind the `RateLimit` service. `serve_loop` provides `LiveRateLimit` with a default keyed budget of 60 requests/minute and burst 20 (capped at 10,000 tracked keys; failing closed on key-cap exhaustion) protecting `/auth/login`, `/auth/register`, and `/auth/recover` per route and client bucket before touching the database. Throttled requests receive HTTP `429 Too Many Requests` with a `Retry-After` header (rounded up to whole seconds, minimum `1`) and JSON `{"error":"rate_limited","message":"Too many requests"}`, complementing the durable per-minute database counters in `rain_attempts`. `WebTests` and `FrameworkTests` provide `NoRateLimit` so deterministic tests under `std.sys.Clock.Fixed` never exhaust buckets; tests that exercise throttling can provide `std.sys.Clock.Test` and `LiveRateLimit(...)` directly.

## Account controls and upgrades

Development defaults to open signup. Set RAIN_REGISTRATION explicitly in production. Choose closed for existing accounts, invite for single-use codes or open for public signup. In invite mode run `rain access invite` privately. Send the returned secret securely and submit it in the invitation field within 24 hours. Keep it out of logs and URLs.

Use `rain access suspend ID` to block an account, `rain access resume ID` to allow a new login or `rain access revoke ID` to terminate its sessions. Use numeric account IDs. On a release host replace rain with ./rain-app. Both session stores require a live fingerprint. Account controls cancel any pending recovery code for that account.

### Verify access without issuing a secret

Use `rain access status ID` or `./rain-app access status ID` against the intended database. Use a positive decimal ID with no sign or leading zeroes. This read-only query returns a small report without refreshing idle timers.

```json
{"schema_version":1,"ok":true,"account_id":42,"suspended":false,"unexpired_grants":0,"recovery_pending":false}
```

The count covers database grants for both session stores within their idle and absolute limits. It cannot tell whether a browser still has its cookie or whether the matching key is installed. After revocation, expect zero grants and no pending code until someone signs in or an operator issues a new code. After suspension also check that `suspended` is true. No account name, code, session identifier or fingerprint appears in the report. Limit distribution of account state to authorized operators.

### Upgrade to runtime 4

Runtime 4 adds the write receipt table and expiry index independently of model migrations. Runtime 3 introduced recovery codes. For apps using [keyed writes](WRITES.md), schedule `prune_writes` and monitor the maintenance queue. Expiry is enforced after 24 hours even if cleanup is late. Check `runtime.pending` in `rain status` even with no new models. Access commands require a current runtime.

1. Before deployment, review `rain runtime --check` or preview `rain upgrade --dry-run`, then run `rain upgrade` to atomically refresh generated runtime files while preserving migration history. Compare `rain entrypoint --source` against your `main.blood`. Merge any new operations and views into `web.json` and `views/`. Add `Cookies` to the effect lists of handlers using cookie, flash or rendering helpers. Allow native form submissions to /auth/recover in any content-type middleware. Update custom session providers as described in the [session guide](README.md).
2. Run `rain views`, review the sorted view parameters and run `rain test --json`. Test the browser policy against your templates. Scripts added through runtime Markup need a same-origin file or an explicitly reviewed custom policy.
3. Drain old listeners and workers. Back up the database and storage. Run `./rain-app migrate` with the new release and production environment, then check `./rain-app status` for installed and required versions of 4, pending false and ready true. Upgrading from 2 or 3 preserves accounts and does not rerun web_backfill.
4. For upgrades from before runtime 3, production cookie names now use the `__Host-` prefix. Ask users to sign in again. A name change does not revoke a copied session at the database. If earlier sessions must be invalidated, run `./rain-app access reset --all` before reopening and replace any needed invitations.

Before reopening a restored installation, run `./rain-app access reset --all` to invalidate restored sessions, invitations and recovery codes. Reconcile suspensions since the backup, restore matching object versions and verify authorized downloads. Configure RAIN_QUEUES with comma-separated queue names for doctor to check worker coverage even while idle. In Ember use chat,images,maintenance.

### Recover an account

1. Verify the person’s identity and numeric account ID through a trusted channel. Rain provides no email verification or automatic delivery. If access is in doubt, suspend the account first. Resolve ownership before resuming it.
2. In a private terminal attached to the correct database, run `rain access recover ID` or `./rain-app access recover ID`. The JSON contains a secret `recovery_code` and an expiry in Unix seconds. Keep stdout out of logs, shared terminals, shell transcripts, tickets and agent prompts. Deliver the code privately. Never ask the user for their password.
3. The signed-out user opens **Use a recovery code** and submits the account name, code and new password. A client can send JSON with `name`, `code` and `password` to `POST /auth/recover` using the usual Origin, cookies and X-CSRF-Token. Use HTTPS in production. No secrets belong in URLs or command arguments.
4. A code expires in 15 minutes. A new code replaces the previous one. Only the fingerprint is stored. Issuing a code alone leaves sessions active. On success, Rain consumes the code, replaces the password and revokes all sessions in one transaction. The user must sign in again. JSON clients receive 204 and should fetch a fresh CSRF token.

Use `access revoke ID` to cancel a code and revoke sessions if delivery fails or a code is disclosed. Recheck account ownership before issuing another.

## SQLite checkpoint latency

The writer periodically copies committed pages from the write-ahead log (WAL) into the database. On a busy listener this can delay other requests. Start with the driver default of 1,000 pages. For an experiment set RAIN_SQLITE_CHECKPOINT_PAGES to a positive integer up to 65,536 on the processes doing the writes. Restart those processes. The generated entrypoint sets and reads back the value on the SQLite writer. Invalid settings, including zero or use with PostgreSQL, fail startup. No schema migration is required. For an existing project review rain entrypoint --source against main.blood.

Each writer has its own setting. A worker using a smaller threshold may checkpoint first. Compare sustained throughput, p95, p99, worst pause and disk use on the intended volume. More pages can mean fewer interruptions but larger individual stalls and more work on recovery. With 4 KiB pages, 8,192 frames take about 32 MiB before overhead. The trigger is not a space limit. Readers can delay reclamation. Keep disk headroom and leave the WAL and shared-memory sidecars in place. This setting leaves synchronous mode unchanged. Remove the variable and restart to restore the driver default.

## SQLite release on one host

Build on the target platform. Review the app's permissions, registration policy, dependency versions and secrets first. Plain generated CRUD has no authentication and refuses production serving. Install the web layer before customizing main.blood.

```sh
rain views --check
rain client --check
rain test --json
blood check
rain build
```

Ship the resulting rain-app binary. Use a dedicated unprivileged user and a persistent private directory on local disk, writable by both processes. Keep database sidecars together. Supply the same environment to all commands through the supervisor.

```sh
export RAIN_ENV=production
export RAIN_REGISTRATION=closed
export RAIN_DB=/var/lib/chat/rain.db
export RAIN_ORIGIN=https://chat.example.org
umask 077
./rain-app status
./rain-app migrate
./rain-app status
```

Before an upgrade, stop traffic and workers, save the previous binary and make a SQLite backup, e.g. `sqlite3 "$RAIN_DB" ".backup '/secure/backup/pre-release.db'"` with a fresh private destination. Verify the backup with `PRAGMA integrity_check`. Run one migrator even if pending is zero, since infrastructure tables are provisioned separately. Do not start services on errors. Migrations are forward only. For rollback, stop both services, preserve the failed database, restore the backup to a fresh path and use the previous binary. Restoring loses writes since the backup.

Supervise two independent foreground commands with restart on failure, the same environment and separate logs.

```sh
./rain-app serve
./rain-app jobs worker
```

The worker handles all non-external queues by default. External queues declared in `external_queues()` must be served by dedicated `jobs worker QUEUE` processes so long-running IO stays off the web event loop and transactional worker. Cover every scheduled and external queue. Set `RAIN_WORKER_STOP_FILE` to drain and exit cleanly after the current job, or `RAIN_WORKER_MAX_JOBS` to exit after a fixed count. SQLite serializes writers. Each web process keeps local connections and reads committed invalidations from a shared database.

Terminate TLS at a local proxy. Preserve Host, Origin and WebSocket upgrades and expose only the HTTPS endpoint. Set `RAIN_ORIGIN` to the exact HTTPS origin with a lowercase host. Omit the path, trailing slash and default port 443. Use canonical decimal ports and listener limits without leading zeroes. `rain doctor` and the listener use the same checks. The doctor reports `session_store` as database, cookie or invalid without echoing arbitrary settings. Run `rain deploy` and review `deploy/Caddyfile.example`. Validate the edited copy with `caddy validate --adapter caddyfile --config PATH` before enabling it.

### Burst handling and CPU use

See [Scaling](SCALING.md) for thread boundaries, systemd instances and multi-host rollout.

One web process multiplexes sockets but runs synchronous handlers on one event loop. The default 256 listener slots include long-lived connections. More sockets do not make a slow query faster. Keep expensive work in jobs and run independent workers on other cores. With SQLite keep write transactions short and benchmark before adding processes against one file. For sustained shared writes, benchmark the PostgreSQL feature with multiple web processes and a total connection budget.

The generated Caddy examples limit ordinary upstream HTTP connections to 16. Excess requests wait in Caddy's transport. The proxy considers the upstream busy around 1,024 active requests and responds with HTTP 503 and `Retry-After: 1`. Admission is approximate under races. Upgrades on `/live/*` use a separate transport with a lower busy threshold of 192. Counts can include other traffic to the same upstream. Keep headroom for live sessions and health checks when tuning listener limits.

The 30-second response header timeout applies after sending upstream. Set client deadlines and edge limits for slow clients, connections and body sizes. The queue is in memory. Disconnects, sustained overload and restarts can still lose pending requests. Never acknowledge durable work before committing a job or receipt.

Generated clients retry once after a 503 with Retry-After of 1–3 seconds plus up to 500 ms jitter, for GET or a keyed operation only. Keep the same write handle after an uncertain outcome. Monitor 503s, p95/p99 latency, memory, database waits and queue age. Reduce admission if wait time exceeds the caller deadline. Review existing proxy files manually when upgrading.

Production rejects dev mode and relative database paths. The web server requires an HTTPS origin and marks cookies Secure. Database sessions are the default. For cookie sessions inject RAIN_SESSION_STORE=cookie and a persistent RAIN_SESSION_KEY through a secret manager as described in the README. Do not log keys or cookies. Blood and Rain are pre-alpha and unaudited. Test behind restricted access before considering public traffic.

## Isolate slow transfers

Keep one listener for local development. In a release, mark each upload, completion and download operation with `"x-rain-transfer": true` in web.json. Run `rain views`, then `rain deploy` and inspect deploy/Caddyfile.transfers. All methods on the matching paths use the same pool. Review wildcard matches and keep unrelated routes on the main listener.

Install the generated rain-transfer@.service template alongside rain-web.service. Leave RAIN_PORT and RAIN_HTTP_LIMIT out of the common environment file. After migrating, start `systemctl enable --now rain-transfer@3101 rain-transfer@3102`. Check both listeners and install the reviewed transfer proxy configuration with your public hostname. Keep the same database, storage, session keys, registration policy and public HTTPS origin on every listener. Only expose the proxy. Keep jobs in separate supervised processes.

The proxy sends up to four concurrent requests to each transfer listener. When both reach capacity, the proxy can return 503. Resume multipart uploads at the confirmed offset. Each transfer process accepts up to eight HTTP connections. The default HTTP limit is 256 and RAIN_HTTP_LIMIT accepts 1 through 256. An incoming partial request has a ten-second progress deadline and a one-minute overall deadline. An S3 call has a 15-second total timeout. Download assembly checks elapsed time between parts and stops starting reads after 25 seconds. Each response still buffers the verified original, up to 32 MiB plus copies and protocol buffers. One blocked storage call still stalls other requests on that transfer process.

Each listener accepts up to 256 live peers (at most 8 per account). Write `live_change(topics,accounts)?` at the end of the application write transaction. The database orders publications with a shared counter. Active hubs poll every 200 ms and retain roughly 2,048 audience batches in the database. A gap triggers an authorized refresh. A socket receives only a change signal. HTTP reads enforce current permissions. Keep the journal private because audience IDs reveal activity. Drain old binaries before a runtime migration.

## Monitor and recover

```sh
./rain-app jobs schedules
./rain-app jobs health maintenance
./rain-app jobs status
./rain-app jobs list maintenance
```

These return JSON without job payloads or deduplication keys. Health exits nonzero without a heartbeat in 30 seconds. Check each queue separately since a global check sees any worker. A heartbeat alone cannot prove progress. Monitor oldest_due against now for waiting work, expired leases and growing discarded counts. List returns the latest 100 jobs. For a known ID, `jobs cancel ID` stops pending work, invalidates an active claim before its transaction, or dismisses a `discarded` job. It cannot undo a committed job. Fix the cause before `jobs retry ID` on cancelled, discarded or retryable work.

## Handler contract

Edit jobs.blood. Use distinct schedule names and positive intervals in Unix seconds. Each schedule fires on its first observed interval and coalesces missed intervals. Multiple workers coordinate through a durable tick record. Use JobSpec.run_at for a one-off future time. Calendar cron expressions and time zones are outside this version.

Claims favor lower priorities (0–9), then earlier due times and IDs. A nonempty key deduplicates active work per queue and worker, retaining the original arguments. If a newer job with that key is active, retrying a cancelled or discarded job returns job_not_modifiable. Review the active work before retrying. Pass IDs and reload records. The default is eight attempts with exponential delay and a small ID-based spread. Abandoned claims expire after 60 seconds. A newer attempt invalidates the previous claim. Keep handlers short and idempotent. For app-defined transactional jobs, Rain runs `perform_job` database changes and completion in the same transaction. Failures roll back changes before recording a retry or discard. Avoid network calls and long computations inside this transaction. For external work (file conversion, outbound HTTP, webhooks), declare the queue name in `external_queues()` and implement `perform_external_job(job, now)` in `jobs.blood`. Rain claims the job and invokes `perform_external_job` outside any database transaction with explicit `sql.Db`, `std.sys.Clock`, `std.sys.Fs`, `std.sys.Net`, `std.sys.Process`, and `std.sys.Env` capabilities. Renew long leases with `renew_job(job, job_clock())?`, check `worker_stopping()` between chunks, tag outbound effects with `job_effect_key(job)`, and return `""` on success or a short non-empty error string to retry with backoff. Wildcard `jobs worker`, `jobs run`, and `rain dev` never claim external queues; run a dedicated `jobs worker QUEUE` process per external queue. Worker stdout emits structured `worker.start`, `job.run` (with `mode`, `outcome`, and `error`), and `worker.shutdown` events. Delivery is at least once. The starter prunes completed and cancelled jobs after seven days.

## PostgreSQL

SQLite stays the default. Use a dedicated PostgreSQL database and a role with permission to create tables and indexes in its current schema. Configure RAIN_DATABASE_URL through a secret manager. The URL shape for an isolated local server is `postgres://USER:PASSWORD@127.0.0.1:5432/DB?sslmode=disable`. Percent-encode credentials. Never pass a live URL as a command argument, check it into Git or log the environment.

```sh
unset RAIN_DB
# Inject RAIN_DATABASE_URL before running the following commands.
rain plan --postgres
rain status
rain migrate
rain ready
rain jobs schedules
rain dev
```

An empty URL, a malformed URL or both database selectors together fail. Check the database field in status before migrating. Use a separate disposable database for integration tests. The generated test suite still uses in-memory SQLite. Exercise your actual PostgreSQL migrations, web requests and two simultaneous workers before promotion.

In production mode `sslmode=verify-full` must appear exactly once in the query string (additional parameters such as `sslrootcert` or `connect_timeout` are permitted; duplicate or percent-encoded `sslmode` keys are rejected). Use a DNS name and trusted certificate. Blood's native PostgreSQL adapter uses pre-alpha SCRAM and TLS code which its authors explicitly warn against using in production. Treat this path as experimental, even when production settings are enabled.

All roles must target the same database. Each process opens its own lazy pool. Budget connections for all processes. Workers claim rows with FOR UPDATE SKIP LOCKED. Short database handlers lock the claim in their transaction. Image workers renew leases between processing stages. Multiple workers can share the database. A migration applies the generated schema to the selected database. Moving existing SQLite data requires a separate export, import, sequence reset and verification plan. Never copy schema_migrations across engines. Use one migrator and back up PostgreSQL with your database tooling. Validate restoration on an isolated database before upgrading.

## Probe and investigate

| Signal | Meaning |
| --- | --- |
| GET /_rain/live | The web loop can answer. Requires the configured Host. |
| GET /_rain/ready | Returns 200 when the migration ledger matches and queue tables can be queried. Returns 503 on database failure or drift. |
| ./rain-app ready | Command-line readiness with JSON and nonzero exit on failure. |
| ./rain-app metrics | JSON snapshot per queue and state, including attempts, due jobs, oldest lag in seconds and expired leases. Counts reflect retained jobs. |
| ./rain-app jobs health QUEUE | Recent heartbeat for that queue or an all-queues worker. Check every active queue. |

Readiness checks database access and migration history. It cannot detect every manual schema edit or guarantee worker progress. The metrics command stays off the public web interface. Use it from a restricted supervisor account. Alert on rising lag, expired claims and discarded jobs.

Collect stderr from the web service. Each handled HTTP request emits an http.request JSON event with Unix time, request ID, HTTP method, static route pattern, numeric route ID, status and through_journal_us. Unmatched requests emit null for both route and pattern. That duration includes the journal write. The duration_us in the recorded request ends before that write. Both exclude socket delivery. Match the X-Request-ID response header to request_id. A 101 event measures the socket handshake only. Job runs include the ID, attempt, time, duration and completion flag. Inline jobs log to stderr and standalone workers use stdout. The runtime omits raw URLs, paths, query strings, headers, SQL parameters, job arguments and message content from those events. Keep proxy logs equally restrictive.

## Linux deployment files

```sh
rain deploy
rain deploy --check
rain release
```

Generation creates missing files in deploy/ and refuses modified templates. Customize installed copies outside the repository. Release checks the templates, model source, view and client signatures, runtime and lockfile presence. It builds one optimized candidate in a private directory after tests, Blood checks and lint. The audit, configured browser suite and migration rehearsal all run against that candidate. Rain checks the executable digest again before moving it to rain-app. On success rain-release.json contains SHA-256 hashes of rain-app, package.lock and web.json plus the migration count. Check the command exit code and compare the binary hash after transfer. A manifest is not a signature. Run the release command on a Linux builder matching the target architecture. It never connects to the deployment host.

1. Provision a dedicated rain account. Put each verified release in a separate directory under /opt/rain and point /opt/rain/current to the selected version. Keep binaries and service files read-only to that account.
2. Install deploy/rain-*.service in /etc/systemd/system. Copy app.env.example to /etc/rain/app.env, mode 0600, owned by root. Replace the example origin and choose one database. Leave RAIN_ENV to the units. Copy and customize Caddyfile.example with the same domain.
3. Drain traffic, stop both previous processes, back up the database and switch the current symlink. Run the following commands as an administrator, stopping on any error.

```sh
systemctl daemon-reload
systemctl start rain-migrate
systemctl enable --now rain-worker rain-web
systemctl is-active rain-worker rain-web
journalctl -u rain-web -u rain-worker -n 50
```

4. Check both HTTP probes through the proxy, worker health and metrics with the service environment before admitting traffic. If a migration fails, keep the services stopped. Restore a compatible binary and backup together. A release may change the schema in ways an older binary cannot read.

## External file storage

Follow [Storage](STORAGE.md) before accepting uploads. With the same environment as the service, run `./rain-app storage check` and inspect `./rain-app storage`. Include original objects in backups. Pause cleanup during recovery.

For remote storage install deploy/rain-storage.timer alongside rain-storage.service, reload systemd and run `systemctl enable --now rain-storage.timer` after migration. This runs `./rain-app storage prune` hourly with jitter. Monitor the service journal and cleanup_due. A growing backlog may require more frequent runs.

## Follow an upload into the worker

Run these with the application database selected. The explain commands read state without contacting object storage. They omit file names, tokens, keys, hashes, file contents and job arguments.

```sh
rain storage explain
rain storage explain messages 42
rain jobs health images
rain jobs list images
```

The first command counts partial, fully received and expired streams. It samples up to 30 cursors and 30 outstanding image jobs, with a suggested next check. The second takes an attachment space and record ID. It reports part count, cached and unsupported variants and the latest job attempt. An empty job list is normal for non-images. A missing heartbeat with queued work warrants checking the worker process. Retry a discarded job only after fixing the cause. Check application authorization if both variants exist and a user still cannot see them.

Include the images queue in worker monitoring. Use the storage timer for local database attachments too if you accept multipart uploads. The service uses the same deployment environment and removes expired partial data.

## Investigate a failed request

Run `./rain-app doctor` with the service environment. Follow [the debugging guide](DEBUGGING.md) to enable temporary recording on web and worker processes, correlate a response with its jobs and test a synthetic reproduction. Production defaults to tracing off. Budget for extra writes and protect the journal like other application data.

## Job ownership

Claims last 60 seconds. A cancelled, superseded or expired attempt cannot renew, complete or report a retry. Keep perform_job short and database-only. For work outside a transaction use the image processor as the example. Call renew_job(job,now) before the lease expires and stop if it returns false. Scope job_effect_key(job) to your deployment and operation at an idempotent receiver. The key survives retries of that job ID. A newly enqueued job receives a different ID. Cancellation cannot undo an external effect. Check queue, worker, attempt and claim_delay_s in each worker report. The delay measures time since the scheduled run time, including time awaiting lease recovery.

Release lint covers authored Blood and generated models. Generated optional runtimes are checked for drift and compilation. The release binary migrates a private SQLite database twice in an isolated environment and must pass `ready` against that database. Regenerate older receipts with `rain release` so their checks include `sqlite_ready`. Copy rain-app, rain-release.json and assets/ together. In that directory run `rain release --check` to compare binary and asset bytes with the trusted receipt and confirm that full verification references the packaged binary, source digest and compiler. Regenerate receipts from earlier versions before packaging. Keep production credentials separate.

Release checking also validates the ordered verification steps, empty skipped list, test success, audit count, browser and integration suite dispositions and migration check. A full web release runs configured Node suites against the staged binary, in browser then integration order. A failed suite blocks publication. Older receipts without the integration field are accepted only when the integration step is absent. The source digest includes deployment templates and JavaScript and JSON test fixtures. Keep the original receipt in trusted storage. The digest alone cannot authenticate a replaced receipt.

## Slow clients and proxy deadlines

Generated Caddy examples use a global servers block. Merge its timeouts once into an existing Caddyfile and check every site sharing those listeners. Headers have 5 seconds, request bodies and response writes have 2 minutes each, and idle connections have 1 minute. Validate upload sizes and long-running responses on a staging proxy before rollout. The deadlines do not bound aggregate response memory. Isolate large transfers and keep admission limits in place.

For older deployments, generate fresh examples in a disposable checkout and review differences against installed configuration. Preserve local edits. `rain deploy` refuses drift. Run `caddy validate --adapter caddyfile --config PATH` on the merged configuration and `rain deploy --check` on the tracked templates.

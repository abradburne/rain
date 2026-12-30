# Debugging a Rain web app

Audit requires a successful owner fixture before scoring SQL use. Check scenario counts and actual statuses. Repair the editable debug.blood fixture if a parent or target account is missing.

Rain 0.0.7 · Blood 0.0.25 · [Example app](https://github.com/abradburne/ember-rain)

A 403 might come from the browser origin, CSRF or an application policy. Start with the failed request's `X-Request-ID` header or a `request_id` in the server log. The generated TypeScript client carries this value as `RainError.requestId` when present.

## From a failure to a test

Run these from the web app directory. Use a disposable database when reproducing bugs.

```sh
rain doctor
rain watch --once --errors
rain explain "$id"
rain watch --trace "$id" --once
rain replay "$id"
```

Set `id` to a retained request ID before the last three commands. For a release binary use `./rain-app` in place of `rain`. The CLI also checks generated web sources, views and the client on disk. A release can only check its runtime environment. Use the same database and environment as the server.

- **Doctor** returns JSON and exits 1 on a failed check. Look at the suggested next step, migration state, journal tables, session configuration and queue health. A due job without a recent matching heartbeat counts as unserved. Inline development workers and manual runs may have no heartbeat. Cleanup due is informational. Storage settings are checked locally. This command does not test access to an external bucket.
- **Watch** emits one JSON object per line. By default it follows new events. With `--once` it drains retained events through the current sequence. With `--trace ID` it includes retained history and follows related jobs. Combine `--after N` (exclusive sequence), `--route N` (numeric route) and `--errors` (HTTP 400 and above or unsuccessful job attempts). Filter by trace alone to include jobs without an HTTP route. A journal.gap event warns when a supplied cursor predates retained history. The journal is best effort. Under concurrent writes, sequence allocation can precede commit. Recheck the trace after a worker finishes.
- **Explain** gives the matched pattern, public operation when available, source hint, cumulative microsecond checkpoints, current linked jobs and up to 100 related events. A stage shows where code ran. A successful enqueue alone says nothing about the job outcome. Use `rain jobs health QUEUE` to check progress.
- **Probe** (`rain probe METHOD PATH [--as ROLE] [--body JSON] [--keyed] [--matrix anonymous,outsider,suspended,duplicate,invalid,invalid_value,scoped_outsider] [--assert-status N] [--assert-sql-max N] [--save-test NAME_tests.blood]`) executes any route directly in isolated in-memory SQLite (`WebTests`) without booting a server or requiring a prior retained request. It reports HTTP status, bounded body preview (redacted for `/auth/*`), exact SQL statement count, duration, trace stages, enqueued jobs, live topics, and per-variation matrix pass/fail. Use `--save-test` to export a standalone regression test atomically.
- **Audit** (`rain audit [--max-sql N]`) sweeps every mounted custom route (`x-rain-route: true`) in `web.json` inside isolated memory, proving runtime denial for `anonymous`, `suspended`, and `outsider` callers on secured routes and checking SQL statement budgets (default 25).
- **Replay** reads one event, closes the source database and invokes the current handler via WebTests with a fresh SQLite database. It substitutes 1 for `{id}`, supplies a synthetic identity when needed and calls your `debug.blood` fixture for a body and seed data. Exit 0 means both status and decision sequence matched, 2 means they diverged and 1 indicates an error or unsupported request. Compare `status_match` and `stage_match`. Unmatched paths, origin failures, socket upgrades and probes are outside replay. Pass `--as anonymous` (no cookie; passes on 401/403), `--as outsider` (second user `"Outsider"`; passes on 401/403/404), or `--duplicate` (sends a keyed POST twice and verifies `Idempotency-Replayed: true`) to probe access control and idempotency in memory.

To keep a regression case, choose a new filename, inspect the generated source and run it.

```sh
rain replay "$id" --test regression_tests.blood && blood test regression_tests.blood
rain replay "$id" --as outsider --test outsider_tests.blood && blood test outsider_tests.blood
```

Read `replayable` and `replay_block` in `rain explain` before requesting a replay. Rain excludes /auth/recover and requests with repeated security headers from replay and test export. A `FlashSkipped` stage means the credential action succeeded but its one-time notice failed. Check the flash table without repeating the action. Use a disposable account and a private browser for recovery checks. Never paste output from `rain access recover ID` or `rain access invite` into an agent conversation or issue. Check the request ID, route and status in `rain explain` instead.

A matching synthetic request can still have a different body, response or database effect. Add application assertions. Binary uploads, real users, exact paths, PostgreSQL behavior and timing races need dedicated fixtures. Test providers isolate Rain's database, sessions and storage. Keep custom handlers and fixtures free of live external effects. Replay executes your application code and is not a sandbox.

## Check a delivery retry

Run `rain explain ID` with the response request ID. For a recorded keyed write, read `write.state`. The journal stores decisions without the key, canonical input or receipt. If the state is absent, never assume that a retry is safe.

| State | Action |
| --- | --- |
| `committed` | Inspect linked jobs. A skipped flash does not undo a committed write. |
| `replayed` | The transaction loaded the previous result. No repeat work should appear in the job list. |
| `input_conflict` | Review the original intent. Do not rotate keys automatically. |
| `result_unavailable` | Review current policy and record visibility. The public response is the same 409 as an input conflict. |
| `invalid_key` | Check the operation flag and key format. |
| `denied` or `validation_failed` | Check access or submitted fields. |
| `unconfirmed` | Investigate the database and transaction path. Never infer a rollback from a failed response. |

`rain replay ID` and `rain replay ID --test` use a synthetic key in an isolated database. For a duplicate, replay first creates a disposable receipt and repeats the request. For input conflicts, your `debug.blood` fixture must accept two calls with the same account and return different valid bodies for 201 and 409. A 303 fixture supplies URL-encoded form fields without CSRF or a key. For an unavailable result, use an explicit deletion or policy fixture in WebTests. Check `replayable` and `replay_block`.

`rain doctor` reports `write_cleanup_lag_seconds`. Zero means no expired receipt is behind by a full second. A positive value measures the oldest backlog. Check the maintenance worker if the lag grows beyond your schedule. A value of -1 means Rain could not inspect the table. The 24-hour retry window is enforced independently of cleanup. See [write receipts](WRITES.md).

## Instrument an app

Use `Trace.mark(.Validation)` for a known decision and `Trace.link(job_id)` for the ID returned by enqueue. Only successful responses below 400 persist links, up to 32 distinct positive IDs. Mark transaction success after commit. Keep application fixtures in `debug.blood`. Compare the generated implementation with `rain debug --source`.

## Operate the journal

Run `rain migrate` after installing the web runtime, even with zero pending model migrations. Back up the selected database first. The web schema adds `rain_events` and `rain_trace_jobs`. Development records by default. Production requires explicit `RAIN_TRACE=1`. Set `RAIN_TRACE=0` on the server and workers to disable recording and restart them. Disabling recording leaves existing rows and ordinary server logs intact.

Each recorded request or worker attempt adds a database write. Rain trims entries older than the latest 2,048 sequence numbers every 64th insert. This is a rolling debugging aid with no delivery guarantee. It excludes raw paths, query strings, bodies, headers, credentials, job arguments and error text. Route templates, job identifiers, outcomes and timings still reveal activity. Restrict database, backup and CLI access. Never paste production journals into public issues.

Inspect sql.statements in rain explain for the traced request handler. A value of -1 means unavailable. Check doctor for worker coverage and scheduler freshness. File export requires a new local filename ending in _tests.blood. Existing tests are preserved.

Web logs emit `http.request` JSON lines on stderr with `at`, `request_id`, `method`, static route `pattern` (`null` when unmatched), numeric `route` (`null` when unmatched), `status`, and `through_journal_us`, which includes the journal write (never raw URLs, paths, or query strings). The journal records duration_us before its own write. Neither includes network delivery. The server prefixes request IDs with a process identifier. Monitor stderr for trace.write_failed events. Busy job journal writes retry up to three times independently of the job handler.

## Checking route behavior

On a custom OpenAPI operation, use `"x-rain-audit":{"status":200,"owner_items":1,"outsider_items":0}` to check scoped collection sizes. On a write, set `notifications` to the expected count and `invalid_value` to true to require a 422 from the status-specific replay fixture. The `invalid` variation sends malformed JSON. Use `invalid_value` for syntactically valid rejected input. Probes redact nonempty authenticated response previews.

For file responses, add `std.sys.Fs` to the needs of `replay_fixture` in
`debug.blood`. Seed the file and matching model row there. WebTests supplies
MemFs for probe, audit and replay. Use synthetic bytes and initialize them
on every invocation, since matrix cases can share the same memory filesystem.

# Changelog

All notable changes to Rain are documented in this file.

## v0.0.9 — 2027-01-01

A workers, public-API, routing, and schema-ergonomics release shaped by building [Pulse](https://github.com/abradburne/rain) (uptime monitoring with outbound HTTPS probing, concurrent workers, public status pages, and HMAC-signed webhooks).

### Added
- **Full Outbound Networking & Parallel Workers (`jobs.blood`)**:
  - Threaded `http.Client`, `tls.Tls`, `crypto.Crypto`, `std.sys.Dns`, `std.sys.TlsRoots`, and `std.sys.Random` into `perform_external_job(job, now)` so outbound HTTP probes and signed webhooks run directly inside `jobs worker` without a separate binary.
  - Added independent `RAIN_WORKER_ALLOW_HTTP=1` and `RAIN_WORKER_ALLOW_PRIVATE_IPS=1` flags (plus `RAIN_WORKER_ALLOW_LOCAL=1` shorthand for dev) so production workers can probe public `http://` targets without disabling SSRF protection.
  - Added `jobs worker [QUEUE] --concurrency N` (`1..64`) spawning `N` supervised child worker processes via `std.os.self_path()` for true parallel execution (`worker.pool_start` / `worker.pool_shutdown`), plus `claim_next_jobs(queue, now, limit)` for single-process `http.Client.execute_all` batching.
- **Managed Dev Workers (`rain dev --with-workers`)**:
  - Added `--with-workers` (combinable with `--no-watch`) to spawn `jobs worker <queue>` for declared `external_queues()` and any `"dev": true` entries in `rain.binaries`, automatically restarting them on rebuild and cleaning up on exit.
- **Validated String Path Parameters & Public CORS Routes (`client.blood`, `web.blood`, `debug.blood`)**:
  - Added validated string path parameters (e.g. `/status/{slug}`, `/api/public/status/{slug}`) on both `x-rain-pages` and `x-rain-route` endpoints, generating `valid_path_segment(s)` + multi-arg `WebRoute` variants on the server, `pathSegment(value)` in `rain_client.ts`, and `path_param(req, idx)` for `web_page`.
  - Added `"x-rain-auth": "public"` (GET-only, route ID range `4000000..4999999`, dispatching to `web_public_action(req)` without rejecting `Origin` or trusting cookies/CSRF) and optional `"x-rain-cors": true` (`Access-Control-Allow-Origin: *`, `Vary: Origin`), verified directly by `rain audit`.
- **Schema Generator Ergonomics (`schema.blood`, `generate.blood`, `orm.blood`, `collections.blood`)**:
  - Added backwards-compatible English pluralization recorded in `Model.table` in `rain.schema` (e.g. `Delivery` → `deliveries`) while preserving existing table names and migration checksums byte for byte.
  - Added nullable columns (`resolved_at:integer?` → `Option<i64>`, `is_null_*` / `is_not_null_*` query helpers) and `:cascade` / `?:set_null` foreign key delete modes (`monitor_id:Monitor:cascade`, `parent_id:Monitor?:set_null`).
  - Replaced the blanket `*Page` model-name ban with pairwise generated-type collision checks so `StatusPage` is allowed unless a `Status` model also exists.

### Improved
- **Actionable `web.json` Diagnostics & Strict Extension Checks (`client.blood`, `views.blood`)**:
  - Replaced opaque `Invalid web.json` errors with structured `path`, `method`, `field`, and `reason` JSON diagnostics.
  - Rejected unknown `x-rain-*` root/operation keys (with an explicit hint pointing `x-rain-page` to top-level `x-rain-pages`) and surfaced `x-rain-pages` in `rain web` / `rain inspect` output.
- **`rain verify --detail` Fallback (`verify.blood`)**:
  - Surfaced bounded `blood check` stderr under `"detail"` when `--detail` is passed on stock Blood 0.0.28 without `check_faults == 1`.

---

## v0.0.8 — 2026-12-31

A schema-recovery, external-worker, custom-auth, and verification release shaped by porting [Buttermint](https://github.com/abradburne/rain) to 100% pure Blood and Rain (zero Python workers, 45 migrations, 47 OpenSubsonic operations, and bounded private media serving).

### Added
- **Independent Canonical Schema History (`rain.schema`)**:
  - Moved the canonical append-only migration history out of the generated comment header in `gen/rain_generated.blood` into `rain.schema` (`{"schema_version":1,"history":[...]}`).
  - `rain upgrade`, `rain fix --apply`, and `rain verify --fix` automatically migrate legacy `0.0.1`–`0.0.7` headers into `rain.schema` and can recover the entire `gen/` directory from scratch if deleted, preserving migration SQL, order, and checksums byte for byte.
- **Native Out-of-Transaction External Job Processing (`jobs.blood`)**:
  - Added app-defined `external_queues()` and `perform_external_job(job, now) -> str` with explicit `sql.Db`, `std.sys.Clock`, `std.sys.Fs`, `std.sys.Net`, `std.sys.Process`, and `std.sys.Env` capabilities.
  - Enforced queue ownership via parameterized `exclude_queues`: wildcard `jobs worker`, `jobs run`, and `rain dev` never claim external queues, keeping slow I/O off the synchronous web event loop.
  - Added `worker_stopping()` (`RAIN_WORKER_STOP_FILE`), `RAIN_WORKER_MAX_JOBS`, structured `worker.start` / `job.run` (`mode`, `outcome`, `error`) / `worker.shutdown` JSON events, and `jobs enqueue QUEUE WORKER [ARGS_JSON]` for one-shot triggers.
- **Non-Cookie Custom-Auth Route Groups (`x-rain-auth: "custom"`)**:
  - Routes marked `"x-rain-route": true` and `"x-rain-auth": "custom"` register in route ID range `3000000..3999999`, stay out of the browser cookie `api` client, and dispatch through `web_custom_action(req)` with automatic browser `Origin` rejection (`403`), zero session-cookie/CSRF evaluation, and a dedicated `"custom"` rate-limit bucket.
- **Typed Named Query Parameters & Binary/206 Responses (`client.blood`)**:
  - Non-collection, non-window routes in `web.json` now accept typed scalar `in: "query"` parameters (`namedQuery(...)`) and `206 Partial Content` / `audio/*` / `image/*` / `video/*` / `application/pdf` binary `Blob` responses.
- **Private File Responses & Bounded Memory Baseline**:
  - Threaded `std.sys.Fs` through authenticated `web_action` dispatch and `MemFs` probe/replay/audit fixtures for `http.serve_file` private media routes.
  - Added `scripts/bench-file-responses.sh` and macOS arm64 baseline measurements in `RUNTIME-MEMORY.md` comparing `2 MiB` vs `16 MiB` `max_buffered_bytes` under 16 concurrent readers and mid-stream disconnects.
- **Browser Deep Links (`x-rain-pages`) & Non-Colliding CRUD Handlers**:
  - Added validated static and parameterized browser page aliases (`x-rain-pages`) sharing the root session and CSRF path.
  - Prefixed private generated CRUD handlers with `crud_handle_*` so application slices can use natural model names without collisions.
- **Preflight, Integration Suites, Multi-Binary Builds, and Role-Aware Audits**:
  - Added `rain version --check` for scriptable pre-scaffold compiler capability checks.
  - Bound optional `tests/integration.mjs` into full `rain verify` and `rain release` with per-suite timing extraction (`{"suites":[{"name":"...","elapsed_ms":N}]}`).
  - Added optional `rain.binaries` (`[{"name":"subsonic","entry":"devices.main"}]`) built by `rain build` and built, digested, promoted, and checked by `rain release [--check]`.
  - Added `x-rain-audit.roles` for custom role status assertions and surfaced the first failing fixture setup phase + error class (`fixture_error`) in `rain audit`.

### Fixed
- **Conflicting job retries**: `modify_job(..., "retry")` refuses retries when another active job owns the same deduplication key (`job_not_modifiable`) instead of raising a unique constraint violation.
- **UTF-8 view form scanning**: Guarded the auth form scanner with an ASCII `<` check before slicing so multibyte UTF-8 characters (accented text, Japanese, emoji) never trigger a compiler trap.

---

## v0.0.7 — 2026-12-29

A single-binary HTTPS, IO-worker, and real-world DX release shaped by building and load-testing [Shelf](https://github.com/abradburne/rain) (~58k req/s raw, 2.8k–4.1k req/s authenticated SSR/API, 1.9k writes/s in 34 MiB RAM on Blood 0.0.25).

### Added
- **Built-In Pure-Blood TLS 1.3 & ACME v2 (`--tls`)** (`tls.blood` → `gen/rain_tls.blood`):
  - Opt-in `--tls` feature flag (`rain new app --tls`, `rain features set --tls`, `rain tls --source`) adds pure-Blood TLS 1.3 termination (`http.BoundServer.run_tls` + `Strict-Transport-Security`), RFC 8555 ACME v2 client (RFC 4648 `base64url`, RFC 7638 P-256 JWK thumbprint, RFC 7515/7518 `ES256` JWS, PKCS#8 PEM, RFC 2986 PKCS#10 CSR with SAN), HTTP-01 challenge responder (`/.well-known/acme-challenge/{token}` + `301` redirect), durable `rain_tls_certs` / `rain_acme_challenges` tables, and `./rain-app tls status|self-signed|renew [DOMAIN]`.
  - `rain deploy` automatically emits `CapabilityBoundingSet=CAP_NET_BIND_SERVICE` and `AmbientCapabilities=CAP_NET_BIND_SERVICE` in `deploy/rain-web.service` when `--tls` is enabled.
- **Out-of-Transaction IO Job Primitives (`jobs.blood`)**:
  - Exposed `pub fn claim_next_job(queue, now)` and `pub fn complete_job(job, now, problem)` alongside `renew_job` so outbound HTTP/webhook/email workers run network I/O outside `sql.tx_write` while keeping full durable leasing, exponential backoff retries, deduplication, and `rain metrics`.
- **1-Line `WebTests` Helpers (`web.blood`)**:
  - Added `test_user(name, password)`, `test_put_json(path, cookie, body)`, and `test_delete(path, cookie)` alongside `test_get` and `test_post_json`.
- **Zero-Noise `blood lint` Default (`rain new`)**:
  - New scaffolds include `blood-lint.json` (`{"allow":["unused_needs","unused_fails"]}`) so uniform framework hooks and slices lint cleanly out of the box.
- **Live-Build View, Asset & Audit Guardrails**:
  - `views.blood`: fails closed (`signup_form_outside_form`) if `{+signup_form}` in `views/signin.rain` is placed outside `<form>`.
  - `assets.blood`: validates named imports from `/assets/rain.js` (`asset_invalid_import`) and catches `location.reload()` inside `/live/*` WebSocket `message` handlers (`asset_live_reload_loop`).
  - `debug.blood`: `audit_missing_indexes` skips `PRIMARY KEY` columns in `sqlite_master` DDL.
  - `verify.blood`: `rain verify` falls back cleanly to plain `blood --json check` on stock Blood `0.0.25` while `rain_check` MCP retains strict `check_faults == 1` gating.

### Fixed
- **Backwards-compatible `rain_generated.blood` header**: Parses `// rain 0.0.1 ` through `// rain 0.0.7 `.

---

## v0.0.6 — 2026-12-28

A Blood `0.0.25` ecosystem, verification, and diagnostics release adopting first-party `pkg/html`, `pkg/verify` finite-state model checking, native fuzzing, stock `blood show --callers` affected-test selection, dead-code/lint automation, and SQLite query-plan index hints.

### Added
- **Blood `0.0.25` First-Party `pkg/html` Integration**:
  - `Markup` now seals Blood's first-party `html.Html` and templates compile to `html.Buffer`.
  - Added typed `{@link:Url}` view bindings (`html.Url`, rejected on invalid/unsafe schemes at parse time, including in props structs and `{#each}` loops).
  - Added `json_script<T: std.Json>(id, value)` backed by `html.Buffer.js_value` for safe `<script id="..." type="application/json">` hydration islands.
  - Exposed `view_classes([(cls, on)])` (`html.classes`), `view_attrs()` (`html.Attrs`), `view_url(raw)`, and `view_local_url(raw)` in `gen/rain_views.blood`.
- **Finite-State Model Checking (`pkg/verify`) & Native Fuzz Tests (`verify_tests.blood`)**:
  - Added `verify` under `test_deps` (pure Blood, `caps: []`, zero runtime footprint) with exhaustive finite-state model checks + fail-first mutation gates for `write_once` idempotency, session rotation/revocation/CSRF binding, and durable job lease/reclaim/dead-letter transitions.
  - Added native `(seed: u64, mut t: std.Tape)` fuzz tests for the view compiler and SQL identifier validator (`blood test --fuzz 50 -k fuzz:`).
- **Executable README Tests (`readme_tests.blood`)**:
  - Verifies quickstart invariants directly inside `blood test`.
- **Stock Blood `0.0.25` Affected Tests (`blood show --callers`)**:
  - When a compiler does not advertise `test_affected: 1`, `rain test --affected` runs bounded BFS (depth 4, max 64 symbols) over `blood --json show --callers` and reports `selection_source: "show_callers"`, falling back cleanly to the full suite when unmapped.
- **Dead-Code & Auto-Fix Linting (`rain fix --preview` / `rain fix --lint`)**:
  - `rain fix --preview` surfaces dead user definitions via `blood --json lint --dead`.
  - `rain fix --lint` runs `blood lint --fix` on user `.blood` files.
- **N+1 & Missing-Index Diagnostics in `rain probe` & `rain audit`**:
  - Flags suspected N+1 `GET` routes (`sql_statements > 10`) and runs SQLite `EXPLAIN QUERY PLAN` on unindexed foreign-key / `*_id` columns, returning concrete `index_hints` with ready-to-run `rain intent apply` commands.
- **Strict Verification, Fuzzing & Store Isolation**:
  - Added `--frozen` and `--read-only-store` to `rain verify` (`rain release` enables `--frozen` automatically).
  - Added validated `--fuzz N|Ns`, `--asan`/`--tsan`/`--ubsan`, `--frozen`, and `--read-only-store` pass-throughs to `rain test`.
  - Adopted Blood `0.0.25` `--slot` store isolation (`--slot rain-dev`, `--slot rain-try`, and concurrent `--slot crud` / `--slot web` in `scripts/test-apps.sh`).
  - Documented `test_deps` + `test_caps` + `std.test.skip` for zero-production-capability test libraries (`pkg/verify`, `blood-html`, `blood-testcontainers`).

### Fixed
- **Backwards-compatible `rain_generated.blood` header**: Parses `// rain 0.0.1 ` through `// rain 0.0.6 `.

---

## v0.0.5 — 2026-12-27

An agent-productivity and fault-resilience release driven by a 5-task automated agent evaluation suite and `crip` fault-injection findings (for Blood 0.0.22).

### Added
- **5-Task Automated Agent Eval Harness (`evals/setup.sh`, `evals/baseline-v0.0.4.md`)**: Reproducible evaluation suite covering multi-tenant comments/permissions, tenant-scoped FTS5 search, single-use SHA-256 invitations, N+1 SQL diagnosis & fix (17 → 2 SQL statements), and non-breaking schema/API evolution (5/5 passing, 55/55 audit checks, 0 findings).
- **Exact Model Helper Signatures in `rain context model NAME` & `add_slice` Stubs**: Returns typed `helpers` (`list`, `find`, `save`, `delete`, `query`, `page`) with exact generated signatures (`save_<plural>(id: Option<i64>, input: Draft<Model>) -> Option<Model>`, `find_<plural>(id: i64) -> Option<Model>`, `<Model>Query`, `<Model>Page { items, meta: PageInfo }`) and includes them in idempotent slice stubs.
- **First-Class `query_param(req, name) -> str` Helper**: UTF-8 + URL-decoded query parameter lookup in `rain_web.blood` returning owned `str`.
- **Status-Aware `write_response_status(req, outcome, status)`**: Supports explicit status codes (e.g. `200` on idempotent `POST` actions) while keeping `write_response` backwards-compatible (`201`).
- **Ergonomic Test Helpers (`test_get`, `test_post_json`)**: Auto-attach `Cookie`, derived `X-CSRF-Token`, `Content-Type: application/json`, and optional `Idempotency-Key` in `WebTests`.
- **One-Time Secret Idempotent Replay (`x-rain-idempotency-secret` / `secret_response`)**: Allows `rain audit`'s `duplicate` check to verify redacted secret replays while still enforcing `Idempotency-Replayed: true`, matching status, and receipt/live/job counts.

### Fixed
- **Fixed `add_slice` `moved_read_param` ownership bug**: Generated slice stubs now use `_user`/`_req`/`_input`/`_actor` instead of moving `read` parameters into tuples, so `rain try '[{"op":"add_slice",...}]'` compiles cleanly on the first shot.
- **Wired `std.sys.Random` into `web_action`, `slice_action`, and `handle_<op>`**: Slice handlers can call `nonce()` cleanly under deterministic `WebTests`.
- **Upgraded `replay_fixture` capabilities**: `debug.blood` fixtures now receive `sql.Db`, `Sessions`, `std.sys.Clock`, and `std.sys.Random` for direct multi-user/multi-row seeding.
- **Actionable `invalid_filter_name` errors**: `rain intent` explains required `eq_`/`contains_`/`gt_`/`gte_`/`lt_`/`lte_` prefixes instead of opaque `invalid_route_intent`.
- **Resumable `rain web` installs (#1)**: `install_web` now resumes cleanly after partial/interrupted writes while `main.blood` is still the plain entrypoint, accepting matching default files while still refusing to overwrite customized files.
- **Registration session-failure response (#3)**: `/auth/register` now responds `503` (`session_unavailable`: *"Account created. Sign in with your name and password"*) if `Sessions.issue` fails after committing the account.
- **Backwards-compatible `rain_generated.blood` header**: Parses `// rain 0.0.1 ` through `// rain 0.0.5 `.

---

## v0.0.4 — 2026-12-27

A performance, reliability, and agent-experience release introducing selectable lean runtimes, crash-safe transactional intent recovery, horizontal scaling templates, release rehearsal, and sustained load/failover verification (for Blood 0.0.22).

### Added
- **Selectable Lean Runtimes (`rain features`, `rain.features`)**:
  - New apps default to `[]` in `rain.features` (SQLite-only lean runtime), with opt-in `--postgres`, `--storage`, `--s3`, and `--images` flags (`rain new NAME [--postgres] [--storage] [--s3] [--images]`, `rain features set ...`, `rain context features`). Missing `rain.features` selects the full runtime for backwards compatibility.
  - Measured on [Board](https://github.com/abradburne/board-rain) ([RUNTIME-MEMORY.md](RUNTIME-MEMORY.md)): release binary shrunk **41%** (`12.05 MB` → **`7.13 MB`**) and idle RSS dropped **20%** (`15.09 MiB` → **`12.1 MiB`**).
- **Asset & Browser Verification (`assets.blood`, `rain verify`)**:
  - `rain verify` syntax-checks `assets/*.js`/`.mjs` via Node `SourceTextModule`, verifies every `/assets/...` reference in `views/*.rain`, strips TypeScript types from `gen/rain_client.ts` into `assets/rain.js` when opted in (`--fix`), runs the route security `audit` (verifying `planned == passed`), and runs `node tests/browser.mjs .blood/rain-dev` when configured.
- **Single-Build Release Rehearsal & Verification (`rain release [--check]`)**:
  - Builds the candidate release binary once, passes it through `audit`, configured browser tests, and two SQLite migration rehearsals against a disposable database, and verifies `rain-app` + `assets/*` SHA-256 digests via `rain release --check`.
- **Crash-Safe Intent Journaling & Recovery (`rain intent recover [--rollback]`)**:
  - Stages both `before.json` and `after.json` preimages with a concurrent-edit fence (`concurrent_edit`), refusing to overwrite newer edits during rollback and allowing safe recovery after interrupted writes.
- **Structured MCP Tools & `map_hashes` Capability**:
  - Added `rain_plan` and `rain_verify` MCP tools, `structuredContent` on MCP tool responses, structured `ops` input on `rain_try`, and `rain_context route --implementation [--tests]`.
  - Added `map_hashes` capability probing and batched `blood --json map --all` prefetch (`rain-callees-v6`).
- **Horizontal Scaling & Load/Failover Verification ([SCALING.md](SCALING.md), [RELEASE-COST.md](RELEASE-COST.md))**:
  - Multi-listener PostgreSQL deployment templates (`rain-web@.service`, `Caddyfile.replicas`, `rain-worker@.service`), `std.tasks.PoolTasks` compute guidance (`scaling_tests.blood`), and sustained soak/slow-client/failover drills in `board-rain` (measured **5,666 req/s** across two local PostgreSQL listeners with **9.4 ms** write p99 and **355–368 ms** controlled standby promotion).

### Improved & Fixed
- **Strict `rain probe` privacy**: Redacts non-empty response body previews to `"[redacted]"` across all routes so request/response data never leaks into diagnostics.
- **Backwards-compatible `rain_generated.blood` header**: Parses `// rain 0.0.1 ` through `// rain 0.0.4 ` so existing apps upgrade cleanly via `rain upgrade`.

---

## v0.0.3 — 2026-12-26

A major template, architecture, and Blood 0.0.22 ecosystem release focused on fast SSR views, clean agent-first directory boundaries, live-reloading `rain dev`, built-in rate limiting, and readable PII-safe logs.

### Added
- **Standard Agent-First Directory Layout (`gen/`, `slices/`, `views/`, `tests/`)**:
  - New apps place all Rain-owned generated files under `gen/` (`gen/rain_generated.blood`, `gen/rain_web.blood`, `gen/rain_views.blood`, `gen/rain_contract.blood`, `gen/rain_debug.blood`, `gen/rain_jobs.blood`, `gen/rain_storage.blood`, `gen/rain_content.blood`, `gen/rain_client.ts`) and vertical slices under `slices/<op>.blood`, keeping `namespace app` with zero `pub`/`use` churn.
  - Legacy flat-root v0.0.1 / v0.0.2 apps are auto-detected transparently via `uses_gen_dir()` so existing apps continue working without migration breakage.
  - Subdirectory-aware `callees.blood` (`workspace_digest` recursion), `test_report.blood` (`slices/foo.blood:42` paths), `devbin.blood` (`gen/` ignored), `context.blood`, `graph.blood`, and transactional `rain try` snapshot/rollback.
- **Static Asset Serving & Externalized Browser Runtime (`/_rain/browser.<hash>.js`, `/assets/*path`)**:
  - Externalized Rain's 11.6 KB browser runtime to `/_rain/browser.<hash>.js` with `Cache-Control: public, max-age=31536000, immutable` and `ETag`/304 support, cutting 11.6 KB from every HTML page response.
  - Added symlink-safe `/assets/*path` serving (`read_regular_bounded_nofollow`, strict path traversal rejection, safe MIME allowlist, `ETag`/304, immutable caching for fingerprinted files). Edits in `assets/` never trigger Blood rebuilds in `rain dev`.
- **Real SSR Template Compiler (`views/*.rain`) — Tiers 1, 2 & 3**:
  - **Split `gen/rain_contract.blood` out of `gen/rain_views.blood`**: Starter `rain_views.blood` dropped 71% (26.3 KB → 7.6 KB), and `.rain`-only edits no longer rewrite the OpenAPI contract or TypeScript client.
  - **Safe double-quoted attribute bindings**: `{@field}`, `{@id:i64}`, `{@total:u64}`, and `{@item.field}` in `href`/`src`/`action`/`class`/`data-*`/`value`. URL attributes use Blood's `http.HtmlBuf.attr_url` (or strict safe-prefix checks); dangerous `on*`/`style`/`srcdoc`/`srcset` and `{+slot}` in attributes fail closed.
  - **Single-buffer structural primitives**: `{#if cond}` / `{#else}` / `{#if !cond}`, `{#each tags as tag}` / `{#each tickets:Ticket as ticket}`, and two-pass validated `{>partial key=@val}` (checking unknown partials, cycles, and argument completeness) — compiling directly to native Blood `if`/`for`/`append_view_*` into one `http.HtmlBuf`.
  - **Named View Props Structs & Typed Bindings**: Generates `pub struct View<Name>` + `render_view_<name>(p)` alongside positional `view_<name>(...)`, and writes `:i64`/`:u64` bindings directly via `html.i64(...)`/`html.u64(...)`.
  - **Compiler-Sealed `Markup` backed by Blood's `http.SafeHtml`**: Replaced unsealed `pub struct Markup { pub html: str }` with `pub struct Markup { priv safe: http.SafeHtml }` (with `Markup.empty()`, `view_text(s)`, `Markup.from_safe(...)`, `Markup.as_str(...)`, `Markup.into_safe(...)`, `Markup.append(...)`), eliminating redundant `into_str()` / `raw_trusted()` round-trips and preparing cleanly for Blood `v0.0.23`'s `pkg/html.Html`.
  - **Structured `file:line:col` JSON Template Diagnostics**: `rain views` / `rain views --check` now report exact `file`, `line`, `col`, `code`, and `message` across 13+ distinct error codes.
- **First-Party `pkg/watch` Live Reload in `rain dev`**:
  - `rain dev` watches `.rain`, `web.json`, and user `.blood` files via Blood's native `pkg/watch` (`FSEvents`/`inotify`/`IOCP`), recompiling views and restarting `.blood/rain-dev` automatically while ignoring `gen/`, `assets/`, and generated files. Added `rain dev --no-watch` for single-process runs.
- **First-Party `pkg/ratelimit` Auth Throttling**:
  - Added `Dep { name: "ratelimit", source: .Blood }` and `pub service RateLimit` (`LiveRateLimit` GCRA `60/min`, burst `20`, `max_keys: 10000` in `serve_loop`; `NoRateLimit` in `WebTests`/`FrameworkTests`), returning HTTP `429 Too Many Requests` + `Retry-After` on `/auth/register`, `/auth/login`, and `/auth/recover` bursts.
- **Agent-Friendly, PII-Safe `http.request` Stderr Logs**:
  - `observe()` now emits static `"method"` and `"pattern"` alongside `"route"`, `"status"`, and `"through_journal_us"`, and emits `"route":null,"pattern":null` on unmatched 404 routes instead of `4294967295`. Raw URLs and query strings are never logged.

### Improved & Fixed
- **Single-buffer `render_page` and `pagination()`**: Eliminated redundant `HtmlBuf` allocations and `SafeHtml` unwrap/rewrap copies.
- **Backwards-compatible `rain_generated.blood` header**: Parses `// rain 0.0.1 `, `// rain 0.0.2 `, and `// rain 0.0.3 ` so existing apps upgrade cleanly via `rain upgrade`.

---

## v0.0.2 — 2026-12-26

An AI-first release focused on single-turn speed, compiler-backed verification, zero-server route probing, co-located vertical slices, and native MCP integration (for Blood 0.0.22).

### Added
- **Native Stdio MCP Server (`rain mcp`)**: Zero-dependency JSON-RPC 2.0 MCP server (`initialize`, `ping`, `tools/list`, `tools/call`) exposing `rain_context`, `rain_graph`, `rain_try`, `rain_probe`, `rain_audit`, `rain_test`, and `rain_check` directly to AI clients.
- **Speculative Transactional Intents (`rain try '<JSON>' [--test] [--detail]`)**: Snapshots touched files, auto-locks `package.lock`, applies batched JSON intents, regenerates views/client, runs structured compiler checks (and optional tests), and automatically rolls back every modified or created file on failure.
- **Co-Located Vertical Slices (`add_slice`) & Full Typed Intent Contracts**:
  - `rain intent` and `rain try` now support typed `req`, `res`, `res_model` (including models created earlier in the same batch), `res_array`, `collection` (`sort`, `filters`), `status`, `public`, and `policy` (`deny` default fail-closed or `authenticated`).
  - `add_slice` generates a self-contained `slice_<op>.blood` (`Req_<op>`, `Res_<op>`, `allow_<op>`, `handle_<op>`, plus `write_once` + inner `sql.InTx` scaffolding for `idempotent: true` routes) and wires `slice_allowed` / `slice_action` automatically in `rain_views.blood` so features and parallel subagents never collide on monolithic `web.json` or `web_app.blood`.
- **Zero-Server In-Memory Route Probing (`rain probe`)**: Executes any web route in isolated in-memory SQLite (`WebTests`) without booting a server or requiring a prior retained request. Reports HTTP status, bounded body preview (redacted for `/auth/*`), exact SQL statement count (via `sql.QueryBudget`), duration, trace stages, enqueued jobs, live topics, `--matrix anonymous,outsider,suspended,duplicate,invalid`, `--assert-status`, `--assert-sql-max`, and atomic `--save-test NAME_tests.blood` export.
- **Automated Runtime Security & SQL-Budget Sweep (`rain audit [--max-sql N]`)**: Probes every mounted custom route (`x-rain-route: true`) in isolated memory for `anonymous`, `suspended`, and resource-scoped `outsider` access regressions plus SQL query budgets.
- **Compile-Time `Authorized` Capability Service**: `web_reply` provides `Authorized` (`Authorized.actor()`, `Authorized.route()`) *only* after `web_allowed` approves a request; domain helpers declaring `needs { Authorized }` are statically enforced by Blood's compiler.
- **Blood Compiler Capability Discovery (`blood --json --version`)**: Probes once per CLI invocation or MCP session, validates `show_callees: 1`, `check_faults: 1`, and `test_affected: 1` independently, keys `.blood/rain-callees-cache.json` and `.blood/rain-dev` on the full compiler image hash (bypassing caches if empty), and exposes compiler capabilities in `rain version`, `rain context`, `rain inspect`, and MCP `initialize`.
- **Structured Check Diagnostics (`check_faults: 1`)**: Consumes Blood's source-ordered `faults[]` array (`code`, `stage`, `item`, `span`, `blocked_callers`, `why.diags[]`, `ty` types, and opt-in bounded `fix`/`args`/`notes` via `--detail`), redacting sensitive fields by default in both CLI and MCP.
- **Compiler-Native Affected Tests (`rain test --affected [--list] [REV | app.def...]`)**: Single-invocation dependency-reachability test selection via `blood --json test --affected`, preserving mixed pass + uncovered-definition refusals, `--list` preview, cached pass accounting, and explicit full-suite fallbacks when mapping is incomplete or definitions are removed.
- **Content-Hashed Dev Binary Cache (`.blood/rain-dev`)**: Runtime and debug commands (`doctor`, `watch`, `explain`, `replay`, `probe`, `audit`, `access`, `status`, `migrate`, `ready`, `metrics`, `jobs`, `storage`) execute the cached native binary directly when sources and compiler hash are unchanged.

### Improved & Fixed
- **Fail-fast `rain verify` + `--fix` + `--detail`**: Runs `check` before `graph` and `test` so load/type/ownership faults surface directly; `--fix` applies `auto_safe` local regenerations before checking; `--detail` surfaces bounded first-failure diagnostics in one turn.
- **Decoupled Framework Tests (`FrameworkTests`)**: Separated 30 built-in auth/session/flash/recovery framework tests from app `web_allowed`/`web_action`/`slice_action` dispatch, cutting affected-test fan-out on slice helper edits from 43/65 tests down to 8/65 in `board-rain`.
- **Wired `Cookies` capability** through `web_action` → `slice_action` → `handle_<op>` so idempotent slices can call `write_once()` / `write_response()` directly.
- **Unified `replay_fixture` pattern matching** in `rain probe` to pass the matched OpenAPI route pattern (e.g. `/workspaces/{id}/tickets`), matching `rain replay`.
- **Fixed `latest_snapshot_rev`** to read `.blood/rain-snapshots/latest` instead of sorting hash filenames lexicographically.
- **Fixed `rain try --test`** with missing `package.lock` so it rolls back cleanly and never reports `tested: true` when tests didn't run.
- **Allowed hyphenated directory names** in `rain new` (normalizing `package.blood` package names) and added explicit `reserved_model_name` errors naming colliding identifiers (e.g. `Ticket`).
- **Backwards-compatible `rain_generated.blood` header**: Parses both `// rain 0.0.1 ` and `// rain 0.0.2 ` so existing v0.0.1 apps upgrade cleanly via `rain upgrade`.

---

## v0.0.1

Initial pre-alpha release of Rain for Blood 0.0.22:
- Typed SQLite/PostgreSQL models, forward-only checksummed migrations, query builder, relationship preloads, and keyset/numbered collections.
- Web runtime with sessions (database & encrypted cookie stores), CSRF, CSP, WebSockets (`live_change`), activity notifications, write receipts (`write_once`), HTML templates (`views/*.rain`), typed TypeScript client (`rain_client.ts`), durable jobs, file storage/S3/image variants, and full-text search.
- Initial agent discovery (`rain context`, `rain graph`, `rain intent`, `rain fix`, `rain verify`, `rain test --brief`), request tracing (`doctor`, `watch`, `explain`, `replay`), and deployment helpers (`deploy`, `release`).

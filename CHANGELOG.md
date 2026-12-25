# Changelog

All notable changes to Rain are documented in this file.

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

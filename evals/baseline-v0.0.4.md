# Rain v0.0.4 Agent Eval Baseline (Driving v0.0.5)

Measured on 2026-12-27 using Rain `v0.0.4` (`8833a0f`, post-P0 #1–#4 fixes) and Blood `0.0.22` (`#8bea9133`, `show_callees: 1`, `check_faults: 1`, `test_affected: 1`) across 5 fresh disposable apps scaffolded by `evals/setup.sh`.

## Scorecard

| Eval | Task | `rain try` | Tests | `rain audit` | Key Measurement |
|---|---|---|---:|---|---|
| **1. `eval_comments`** | Multi-tenant Project + Membership + Comment + idempotency | Pass (1st shot) | **59/59** | **13/13** (0 findings) | `check`: 277 ms, `audit`: 8.4 s (cold) |
| **2. `eval_fts`** | Tenant-scoped FTS5 Knowledge Base (`--storage`, `matching_ids`) | Pass (1st shot) | **62/62** | **13/13** (0 findings) | `check`: 916 ms, `invalid_filter_name` verified |
| **3. `eval_invites`** | Single-use SHA-256 Workspace Invitations (`std.sys.Random`) | Pass (1st shot) | **59/59** | 11/13 (2 `duplicate` findings*) | Proved `duplicate` audit conflict on one-time secret endpoints |
| **4. `eval_perf`** | Planted N+1 SQL regression diagnosis & fix (15 tasks) | — | **58/58** | **4/4** (0 findings) | **17 → 2 SQL statements (−88%)**; `audit` caught N+1 in 39 ms |
| **5. `eval_nonbreaking`** | Add `priority`, index, `archiveTask` w/ `rain client --compare` | Pass (1st shot) | **57/57** | **12/12** (0 findings) | `rain client --compare before.json`: `added: 1, removed: 0, changed: 0` |

*\*In Eval 3, all 59/59 unit tests passed (including single-use 409, expiry 403, outsider 403, and hash-only storage). `rain audit`'s `duplicate` check flagged `createInvite` because one-time secret creation redacts the raw token on replay (`first.body != second.body`).*

---

## Fixes Already Landed From Pass 1 (in `857f2b3` & `8833a0f`)

1. **Fixed `add_slice` `moved_read_param` bug** (`intent.blood`): Stubs now use `_user`/`_req`/`_input`/`_actor` instead of moving `read` parameters into tuples, so `rain try '[{"op":"add_slice",...}]'` compiles cleanly on the first shot.
2. **Wired `std.sys.Random` into `web_action` / `slice_action` / `handle_<op>`** (`web.blood`, `views.blood`, `intent.blood`): Handlers can call `nonce()` cleanly under deterministic `WebTests`.
3. **Upgraded `replay_fixture` capabilities** (`debug.blood`): Fixtures now receive `sql.Db`, `Sessions`, `std.sys.Clock`, and `std.sys.Random` for direct multi-user/multi-row seeding.
4. **Actionable `invalid_filter_name` errors** (`intent.blood`): Explains required `eq_`/`contains_`/`gt_`/`gte_`/`lt_`/`lte_` prefixes instead of opaque `invalid_route_intent`.

---

## Empirical P0 / P1 Hit-List for Rain v0.0.5

Every item below caused **real failed turns** during the 5 evals:

### P0 — Eliminate Top Agent Round-Trip Friction
1. **Model helper discoverability (`save_<plural>`, `find_<plural>`, `Draft<Model>`, `PageInfo`)**:
   - *Observed*: Hit `unbound_name` across **all 5 evals** (`create_project`/`ProjectInput` vs actual `save_projects(.None, DraftProject { ... })`, `find_task` vs `find_tasks`, `PageMeta` vs `PageInfo`).
   - *Fix*: Include exact generated helper signatures (`save_<plural>`, `find_<plural>`, `Draft<Model>`, `<Model>Query`, `<Model>Page`) in `rain context model NAME` and in the `add_slice` stub comment.
2. **First-class `query_param(req, name) -> str` helper in `rain_web.blood`**:
   - *Observed*: Reading `?q=...` in `eval_fts` took **4 failed `blood check` turns** fighting `req.query() -> [u8]`, `std.text.from_utf8_slice`, `std.url.decode_component` arity, and `view_escapes` borrows.
   - *Fix*: Provide `pub fn query_param(req: http.Request, name: str) -> str` (URL-decoded, owned `str`) in `web.blood`.
3. **`write_response` status support (`write_response_status(req, outcome, status)` or honoring route status)**:
   - *Observed*: In `eval_nonbreaking`, `POST /tasks/{id}/archive` declared `status: 200` in `web.json`, but `write_response(req, outcome)` hardcoded `201`, failing `rain audit` until patched with `res.status = 200`.
   - *Fix*: Add `write_response_with(req, outcome, status: u16)` (or emit it in `add_slice` when `op.status != 201`).
4. **Test auth ergonomics (`as_user` / `test_post` in `WebTests`)**:
   - *Observed*: Passing `test_session("Owner")` directly to `csrf_token(owner, "")` caused `403` in **3 of 5 evals** (`cookie_value(owner, "rain_session")` was required).
   - *Fix*: Add concise `test_req(method, path, cookie)` / `test_post_json(path, cookie, body)` helpers in `web.blood` (auto-attaching Cookie + CSRF + JSON Content-Type) and mention them in `SKILL_TEXT`.

### P1 — Database Efficiency, One-Time Secrets & FTS
5. **One-time secret idempotency in `rain audit`**:
   - *Observed*: `eval_invites` (`createInvite`) intentionally omits the raw token on idempotent replay; `rain audit`'s `duplicate` check assumes `first.body == second.body`.
   - *Fix*: Support `"x-rain-idempotency-secret": true` (or check `Idempotency-Replayed: true` + matching status without requiring identical secret bytes).
6. **N+1 / query-plan hints in `rain probe` & `rain audit`**:
   - *Observed*: `rain probe` and `rain audit` caught the 17-statement N+1 cleanly (`sql_statements: 17`), which is awesome — adding the top repeated SQL shape / `EXPLAIN QUERY PLAN` scan warning when `sql_statements > budget` will make diagnosis instant even on unfamiliar codebases.
7. **Deterministic `WebTests` clock default (`web_now()`)**:
   - *Observed*: `Clock.Fixed` starts at `0`, so `used_at = web_now()` wrote `0` and looked "unused" (`used_at > 0` failed in `eval_invites`).
   - *Fix*: Document `Clock.Fixed` epoch `0` clearly or start `WebTests` at a non-zero fixed Unix timestamp (e.g. `1_700_000_000`) so timestamp-based expiry/used checks behave realistically in tests.

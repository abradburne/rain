# Rain

An **AI-first** web framework for [Blood](https://github.com/anomalyco/blood). Rain is built for agents to write, check, probe, audit, debug, and ship typed web apps at maximum speed—with a native stdio MCP server (`rain mcp`), speculative transactional intents with auto-rollback (`rain try`), co-located vertical slices (`add_slice`), zero-server in-memory route probing & security auditing (`rain probe`, `rain audit`), compile-time `Authorized` capabilities, cached dev binaries, SQLite/PostgreSQL migrations, OpenAPI 3.1, and isolated HTTP tests. The CLI and generated server are written in Blood.

[Developer site](https://bloodrain.dev/) · [Guides](https://bloodrain.dev/docs) · [Agent reference](https://bloodrain.dev/llms.txt) · [Board example](https://github.com/abradburne/board-rain) · [Ember example](https://github.com/abradburne/ember-rain) · [Website source](https://github.com/abradburne/rain-website)

[Benchmark SQLite writes](https://github.com/abradburne/ember-rain/blob/main/BENCHMARKS.md) and review [checkpoint latency](OPERATIONS.md#sqlite-checkpoint-latency) before changing `RAIN_SQLITE_CHECKPOINT_PAGES`. See `rain inspect` for the accepted range.

## Choose the runtime

New apps use SQLite. Run `rain features` to inspect the selection. The JSON array in `rain.features` records the explicit flags. Commit it alongside the manifest, lockfile and generated sources. Existing projects without that file keep their original full runtime.

| Flag | Included in the build |
|---|---|
| `--postgres` | PostgreSQL adapter in addition to SQLite |
| `--storage` | File uploads, database storage, search and cleanup |
| `--s3` | S3 provider and storage |
| `--images` | Image codecs, preview jobs and storage |

```sh
rain new studio --postgres
cd studio
rain web
rain features set --postgres --images
rain features
rain verify
```

Use `rain features set` to replace the entire selection. With no flags it restores SQLite only. Use the command instead of editing the array alone. It updates the standard entry point, package, generated runtime, storage registry and existing lock. It refuses customized scaffolds and never deletes stored data. Commit your work first. Review deployment templates separately and regenerate them in a clean directory if the selection changes. Before removing a provider, migrate any dependent data and drain its workers. Use `rain migrate` to provision newly enabled tables.

`RAIN_DATABASE_URL` and `RAIN_STORAGE` configure compiled providers. They cannot activate missing code. `rain build`, preview and release use optimized builds with `--opt z`. See [Board measurements](RUNTIME-MEMORY.md).

## Probe, audit and debug a web request

Test any route in isolated in-memory SQLite **without booting a server or creating a database**:

```sh
rain probe POST /tasks --as owner --body '{"title":"Ship"}' --matrix anonymous,outsider,suspended,duplicate --assert-sql-max 5 --save-test task_tests.blood
rain audit --max-sql 25
```

For live server requests, run `rain doctor` and `rain watch --once --errors`. Give the response’s `X-Request-ID` to `rain explain ID` to see where it failed and which jobs followed. Use `rain replay ID` to compare a synthetic request in memory, `rain replay ID --as anonymous`, `--as outsider` or `--duplicate` to probe access and idempotency, or `--test` to generate a Blood test. All runtime and debug commands reuse a content-hashed dev binary (`.blood/rain-dev`) so repeated runs execute in milliseconds. See [debugging and privacy](DEBUGGING.md).

## Start with an API

Build a paired toolchain from adjacent Blood and Rain checkouts with a working Blood bootstrap compiler. A 0.0.28 banner alone cannot establish compatibility. From Rain run

```sh
tools=$(mktemp -d)
(cd ../Blood && blood build blood.drive.main -o "$tools/blood" && BLOOD_STD_STORE=0 "$tools/blood" build --std-store "$tools/std-store")
export PATH="$tools:$PATH"
blood build -o "$tools/rain"
rain version --check
```

Run `rain version --check && rain new demo` outside an app or in CI. The check reads the compiler version and capabilities without creating files. It exits nonzero for an unavailable compiler, a version below 0.0.28 or a missing revision. The lock and std-store still need a real build. Plain `rain version` remains diagnostic.

Keep the three outputs together. Check for show_callees, check_faults, test_affected and map_hashes revision 1. Use Node 24 for module checks. Import `/assets/rain.js` from your browser entry point and run `rain verify --fix` to regenerate it from the public client. Full web verification runs asset checks and isolated route audits. In trusted web projects, full verification and release run `tests/browser.mjs` and then `tests/integration.mjs` when present. Each Node runner receives the app binary path as its first argument and must exit nonzero on failure. Use disposable data and shut down child processes before returning. Check `ran` and `skipped` in the receipt. Scoped checks skip both runners.

```sh
cd ~
rain new studio
cd studio
rain generate model User name:string
rain generate model Project name:string creator_id:User
rain generate model Assignment project_id:Project user_id:User
rain generate unique Assignment project_id user_id
rain generate model Task project_id:Project creator_id:User body:string
rain generate add Task sent_at:integer --dry-run
rain generate add Task sent_at:integer
rain plan
rain test --json
rain migrate
rain serve
```

Use singular PascalCase names. Table and collection names lowercase the model and append s. Fields start with a lowercase letter and accept lowercase letters, digits and underscores. Declare 1–32 fields. All are required. Rain assigns integer ids. Scalar types are `string`, `integer`, `boolean` and `float`. A field like `creator_id:User` targets an earlier model and generates an indexed foreign key. Deleting a referenced parent fails with HTTP 409. An assignment is a join model with a composite unique index.

| Request | Result |
| --- | --- |
| GET /tasks | Collection of tasks in ID order |
| POST /tasks | Create a task |
| GET, PUT, DELETE /tasks/1 | Read, fully replace or delete |
| GET /projects/1/tasks | Tasks scoped to project 1, use sort=-id for newest first |
| GET /tasks/1/relationships/creator_id | The user who created task 1 |
| GET /openapi.json | Same document as `rain routes` |

`rain inspect` lists exact paths and typed functions including `tasks_by_project_id` and `parent_tasks_creator_id`. Call them from any Blood function with `needs { sql.Db }`. The second reference to the same parent gets a `/by_FIELD` suffix on its collection path.

## Collections

Start with `rain context collection listTask`. It shows the public sort values, filter types, size limits and links without loading the entire API. For an existing app run `rain upgrade --dry-run`, review the change from bare arrays to `{ items, meta }`, then run `rain upgrade` and regenerate the client. The plain CRUD list and has-many endpoints use this envelope. The low-level `list_*` and relationship convenience functions still return at most 100 records. Use the query API for paging.

```sh
curl 'http://127.0.0.1:3000/projects/1/tasks?size=20&sort=-id&contains_body=ship'
curl 'http://127.0.0.1:3000/tasks?eq_creator_id=1&gt_id=10&page=2&size=10'
```

- Start without a page number for keyset pagination. Follow `meta.next` or `meta.previous` on the same path, replacing its query. Empty strings mark boundaries. Each query reads at most one extra **result** row and skips the count. A continuation also resolves its numeric anchor inside the filtered scope. These IDs are public positions, never credentials. Removed or inaccessible anchors give HTTP 400 with `stale_cursor`. Restart at the first page. Changing a sort value while paging can move a row.
- Use `page=1` through `1000000` for numbered pages with an exact filtered count, offset and `meta.pages`. Counts and rows are separate statements. Cursor mode returns page 0 and -1 for total and pages. Size defaults to 25 and accepts 1–100.
- Use `sort=name` or `sort=-name` for ascending or descending order. ID breaks ties in the same direction. Index the scope, sort column and ID for frequent queries. Combine `eq_FIELD`, numeric `gt_FIELD` and `lt_FIELD`, and text `contains_FIELD` with AND. Contains escapes LIKE wildcards and uses database lowercasing. It can scan rows and Unicode case handling differs by engine.
- Unknown keys, empty values, duplicates, malformed encoding and mixed page/before/after return 400. Reset pagination when changing filters. Keep values within 256 UTF-8 bytes and queries within 4096 bytes including encoding.

### Web collections

See [Ember's GET /users](https://github.com/abradburne/ember-rain/blob/main/web.json). Put `"x-rain-collection": true` on a GET operation. Copy its five paging and sort parameters, set the sort enum and default, and list only permitted filters and response fields. Keep types aligned with your model. Run `rain views` to generate the policy and typed client. Check access on every request, then scope the query **before** paging. The JSON helper serializes whole model rows. For sensitive columns project the items yourself with `collect`.

```blood
let users = UserQuery {}
let account = user.id
users.filter(sql"id <> $account")
return users.collection(req,collection_op_list_users())?
```

For HTML, call `users.collect(raw_query,collection_op_list_users())?`, handle `.Err(code)` with a 400, then render `pagination(page.meta)` into a trusted slot. Query links work without JavaScript. For dialogs, `Rain.pagination(nav, meta, load)` updates Previous and Next buttons and calls load with the query suffix.

```ts
const result = await api.list_users({ sort: "name", contains_name: "Ada", size: 12 })
if (result.meta.next) {
  const next = await api.list_users({
    sort: "name", contains_name: "Ada", size: 12,
    after: result.items[result.items.length - 1].id
  })
}
```

## Agent workflow

Start in the app directory—or connect your AI client directly to `rain mcp` (native stdio JSON-RPC 2.0 MCP server exposing `rain_context`, `rain_graph`, `rain_plan`, `rain_verify`, `rain_try`, `rain_probe`, `rain_audit`, `rain_test`, and `rain_check`).

```sh
rain context
rain context --snapshot
rain context find task
rain context model Task
rain context route createTask
rain context views
rain graph --check
rain try '[{"op":"add_model","name":"Milestone","fields":["title:string"]},{"op":"add_slice","method":"get","path":"/milestones","id":"listMilestones","res_model":"Milestone","collection":true,"policy":"authenticated"}]'
rain probe GET /milestones --matrix anonymous,suspended --assert-status 200 --assert-sql-max 5
rain audit --max-sql 25
rain verify --fix --detail
```

- **Standard directory layout (`gen/`, `slices/`, `views/`, `tests/`)**: New Rain apps store canonical migration history in `rain.schema` and place all Rain-owned generated files under `gen/` (`gen/rain_generated.blood`, `gen/rain_web.blood`, `gen/rain_views.blood`, `gen/rain_client.ts`, etc.) so generated code is fully recoverable with `rain upgrade` and never hand-edited, vertical slices under `slices/<op>.blood`, templates under `views/*.rain`, and app tests under `tests/*_tests.blood`. Existing flat-root apps remain fully supported.
- **Co-located vertical slices (`add_slice`)**: Instead of editing monolithic `web.json` and `web_app.blood`, `rain intent apply` / `rain try` generates a typed OpenAPI contract and a self-contained `slices/<op>.blood` (`Req_<op>`, `Res_<op>`, `allow_<op>`, `handle_<op>`), automatically wired via `slice_allowed` and `slice_action` in `gen/rain_views.blood`. Multiple features and parallel subagents never collide.
- **Speculative transactions (`rain try '<JSON>' [--test]`)**: Snapshots touched files, applies the intent, regenerates views/client, runs `blood check` (and optional tests), and **automatically rolls back every change on failure** so broken edits never dirty the checkout.
- **Compile-time `Authorized` capability**: `web_reply` provides `Authorized` (`Authorized.actor()`, `Authorized.route()`) *only* after `web_allowed` returns `true`. Domain helpers declaring `needs { Authorized }` cannot be called from unauthenticated or unauthorized code paths—enforced by the Blood compiler.
- **Single-turn verification, fuzzing, lint fixes & affected tests**: `rain verify` runs `check` before `test` to fail fast on type errors. Pass `--fix` to auto-refresh stale local outputs, `--detail` (on `verify` or `test --brief`) to include bounded first-failure output inline, and `--frozen` / `--read-only-store` for strict offline/read-only CI verification (`rain release` enables `--frozen` automatically). `rain test` also forwards `--fuzz N|Ns` and `--asan`/`--tsan`/`--ubsan`. Use `rain fix --preview` to surface drift, graph issues, and dead user definitions (`blood lint --dead`), and `rain fix --lint` to run `blood lint --fix` on user files. Use `rain test --affected [REV|app.def...]` to run only reaching tests via `blood test --affected` or stock Blood 0.0.28 `blood show --callers`. `rain probe` and `rain audit` flag suspected N+1 GET queries and unindexed foreign-key scans via SQLite `EXPLAIN QUERY PLAN`.

Read [Agent workflows](AGENT_WORKFLOWS.md) for paging, failure handling, coverage boundaries and measured token counts on Ember.

## Migration limits

Rain 0.0.9 supports forward-only table creation, scalar column additions (including nullable `?` columns), `:cascade` / `?:set_null` foreign keys, English pluralization in `rain.schema`, indexes and unique constraints via unique indexes. Added columns backfill with zero or an empty string. Define required references when creating a table. Review uniqueness against existing data first. No automatic down migrations, arbitrary SQL editing or schema introspection. Checksums verify migration history, not manual changes to live tables.

## Accounts, authorization and WebSockets

Run `rain web` from a new app before customizing main.blood. It adds a browser sign-in page, a policy file, an OpenAPI document and the Blood server runtime. Run `rain migrate` afterward, even with no models. The accounts and sessions tables are provisioned separately from the model history. Open http://127.0.0.1:3000 after `rain serve`.

```sh
rain new portal
cd portal
rain web
rain inspect
rain views --check
rain migrate
rain serve
```

- First get /auth/csrf, then send the returned token in X-CSRF-Token on writes with the same cookies. POST JSON with `name` and `password` to /auth/register or /auth/login. Passwords must be 12–256 bytes. GET /auth/me reads the current principal. POST /auth/logout revokes the session. Send Origin http://127.0.0.1:3000 on writes and WebSocket upgrades. Use the session cookie, and never put credentials in a URL.
- Web apps **deny model routes by default**. In web_app.blood implement web_allowed for specific operations, web_action for server-owned fields and web_subscribe for each channel. web_registered runs inside the registration transaction. Edit web.json alongside the policy. This document drives both rain routes and the authenticated /openapi.json response. rain inspect also lists internal model operations. Those are distinct from public routes.
- Connect a browser WebSocket to /live/{topic}. The default policy permits the signed-in user's numeric id. Call `live_change([topic],[])?` inside the transaction that writes the change. Each web process polls the shared database every 200 ms while it has connected peers. A changed event on connection or update means the client should fetch authorized data over HTTP. Notifications can coalesce. The channel handles control frames and only delivers server notifications. Use HTTP for mutations. Clients must reconnect after disconnects.
- Run `rain test --json` and test the live server. The generated CRUD tests exercise model operations in isolation and bypass the web policy. Test access rules separately.

### Restrict audiences and test policies

Inside a generated web app, use `can_manage(Access { audience, owner, member })` to require a participating owner. Choose `.Open` for a public directory, `.Restricted` for selected accounts and `.Fixed` for a group whose membership cannot be changed. Enforce read permissions in the database query and independently in web_subscribe. Rain does not infer model permissions from a field name.

`account_set(actor.id, selected)` returns a sorted, distinct vector including the actor, or None for nonpositive ids or over 256 selected entries. Validate the accounts against your database. Encode the result as JSON for a stable unique key and perform lookup and creation inside one write transaction.

For an audience change, call `live_change([topic],affected_accounts)?` within the same write transaction. Each connection may combine up to eight distinct authorized subscriptions. Ember uses `api.subscribe(["me",0,roomId])`. Losing permission for any topic closes that connection. Refetch membership and reconnect with the current set.

```blood
test "protected resource" {
    provide { WebTests } {
        migrate()?
        web_schema()?
        let cookie = test_session("Ada")?
        assert as_user(cookie, .Get, "/auth/me").status == 200
        assert as_user(cookie, .Post, "/auth/logout").status == 204
        assert as_user(cookie, .Get, "/auth/me").status == 401
    }
}
```

WebTests uses in-memory SQLite, `Clock.Fixed` (`web_now() == 0` unless you provide `Clock.Test`), and the same cookie lookup, routes and application policy as the listening server. Use `as_user(cookie, method, path, body)` for quick calls, or `test_get(path, cookie)` and `test_post_json(path, cookie, body, key)` to build `http.TestReq` values with session cookies, derived CSRF tokens, JSON `Content-Type`, and optional `Idempotency-Key`. Inside handlers, read decoded URL query parameters with `query_param(req, "name")`. The adapter skips the network, host/origin validation and WebSocket framing. Test those with browser sessions. `rain web --source` prints the current runtime to stdout so agents can diff it against an installed rain_web.blood without changing files.

## Views

Put trusted HTML in `views/*.rain`. A file named `home.rain` containing `<h1>Hello, {@name}</h1>` compiles to `view_home(v_name: str)`, `append_view_home(mut html, v_name: str)`, a named props struct `pub struct ViewHome { pub name: str }`, and `render_view_home(p: ViewHome)` / `append_view_home_props(mut html, p: ViewHome)`. Each distinct binding becomes a parameter sorted by binding name.

Templates compile straight into a single `html.Buffer` (`pkg/html`) with zero intermediate allocations:

- **Typed & text bindings**: `{@title}` (`str`, SIMD-escaped), `{@id:i64}` (`buf.i64`), `{@total:u64}` (`buf.u64`), `{@link:Url}` (sealed `html.Url`), `{+body}` (compiler-sealed `Markup` slot backed by Blood's first-party `pkg/html` `html.Html`).
- **Safe double-quoted attribute bindings**: `<a href="{@url}">` (validated via `buf.attr_url`), `<a href="{@link:Url}">` (sealed `html.Url`), `<a href="/tickets/{@id:i64}" class="pill pill-{@status}" data-id="{@id:i64}">`, `<input value="{@title}">`. Templated URLs require a static prefix starting with `/`, `./`, `../`, `#`, `http://`, or `https://`. Dangerous attributes (`on*`, `style`, `srcdoc`, `srcset`), `{+slot}` in attributes, unquoted/single-quoted bindings, comments, `<script>`, and `<style>` fail closed with `file:line:col` diagnostics.
- **Conditionals & loops**: `{#if active}...{#else}...{/if}`, `{#if !hidden}...{/if}`, `{#each tags as tag}<li>{@tag}</li>{/each}`, and typed struct loops `{#each tickets:Ticket as ticket}<a href="/tickets/{@ticket.id:i64}">{@ticket.title}</a>{#if ticket.done}<span>Done</span>{/if}{/each}`.
- **Zero-copy partials**: `{>badge label=@status}` or `{>card item=@ticket body=+extra}` compile directly to `append_view_<name>(mut buf, ...)` in the same buffer, with compile-time checks for missing/unknown arguments and partial cycles.

`rain views` writes `gen/rain_views.blood`, `gen/rain_contract.blood`, and `gen/rain_client.ts`. `rain views --check` reports stale files without rewriting them. Test and serve refresh the generated file. Commit the sources and output together. This is a small context scanner, not a full HTML parser. Inspired by [Herb](https://herb-tools.dev/) and [HEEx](https://hexdocs.pm/phoenix_live_view/Phoenix.Component.html).

## Runtime boundaries

The server uses Blood's `crypto.awslc` backend (statically linked AWS-LC + Argon2id) and WebSocket helpers on plain loopback HTTP (or native TLS 1.3 via `tls.awslc` when `--tls` is enabled). Both session modes use HttpOnly SameSite=Strict cookies and an eight-hour lifetime. Account names are 1–48 printable ASCII bytes and matched case-insensitively. Login, registration and recovery enforce in-memory GCRA throttling via Blood's `pkg/ratelimit` (`RateLimit` service, 60/min with burst 20, returning `429` with `Retry-After`) in front of per-client-IP (60/min, IPv6 normalized to `/64`), per-(IP, account) (6/min) and global safety-valve (300/min) limits in the database. `rain dev` watches `.rain`, `web.json` and user `.blood` files via `pkg/watch` for automatic live reload (pass `--no-watch` to run without watching, and `--with-workers` to spawn declared `external_queues()` workers and `"dev": true` `rain.binaries` alongside the dev server). The socket hub supports up to 256 local connections (at most 8 per account) and checks session and topic authorization on updates and periodically. Production requires RAIN_REGISTRATION set to closed, invite or open. Development defaults to open. See [account controls and upgrades](OPERATIONS.md). Use disposable credentials for development. See [operations](OPERATIONS.md) for single-host production configuration with external TLS. To recover a verified account, follow the [operator recovery guide](OPERATIONS.md#recover-an-account). A signed-out user submits a private code and new password through the sign-in page. Successful recovery terminates every session for that account.

See [AGENTS.md](AGENTS.md) for development and verification commands.

## Activity and notification delivery

Run `rain migrate` to install the runtime tables alongside sessions. They are idempotent web infrastructure outside the app migration count. Use the same application service for server-rendered pages and JSON clients.

1. Set x-rain-route to true on extra operations in web.json. Authorize the session and topic in `web_allowed`. Implement the handler in `web_action`, document it in web.json and compile with `rain views`.
2. In the write transaction, call `record_activity(recipient, topic, event_id, actor, targeted, fallback)` for each authorized recipient. Use increasing positive IDs within a topic. The actor is skipped. Delivery is idempotent. Choose everything, mentions (targeted events only) or nothing. The pending table stores IDs and an alert flag. It grows with unread events times recipients.
3. Within the transaction call `live_change([],[recipient])?`. Treat the socket as an invalidation. Fetch `activity(account, topic, fallback)` on connect, change and reconnect. It returns unread, alerts, first_id, latest_id and preference. Derive account from the session. Verify access even when the client already holds a live connection.
4. Validate that the acknowledged event belongs to the topic. In a write transaction call `read_through(account, topic, event_id)`. Earlier acknowledgements cannot erase newer activity. Use `set_preference(account, topic, value)` for future deliveries. Call `forget_activity(account, topic)` in the transaction removing access.
5. For a dual-format endpoint, branch on `wants_fragment(req)` (HX-Request true or text/html first in Accept). Render a compiled, escaped view for HTML and a typed response for JSON. Wrap both with `private_variant` to set Vary. The listener sends private, no-store. Same-origin SPA clients use the session cookie and fetch JSON. No frontend runtime is required. This is a small opt-in convention, without full media negotiation or an Inertia protocol adapter.

### Session boundary

Use `rain access status ID` to inspect suspension, unexpired grants and pending recovery on the operator host without printing credentials. See [how to verify revocation](OPERATIONS.md#verify-access-without-issuing-a-secret).

A generated web app selects a Blood `Sessions` provider on startup. Both built-in providers use a 30-minute idle timeout and an eight-hour absolute lifetime, a fresh cookie on login and registration, and immediate logout revocation. A provider supplies `issue(id, verified_salt) -> Option<str>`, `resolve(raw, refresh)` and `revoke(raw)`. To implement another store, provide a layer implementing those operations around `serve_sessions()`. Check that the account is active and the verified salt is still current in the transaction that publishes a session. Return `.None` if either check fails. Both built-in stores do this so a sign-in racing a password reset cannot resurrect an old credential. HTTP and live subscriptions use the same resolver. Only authenticated HTTP activity refreshes idle time, at most once per minute. WebSocket checks and still_authorized(user, req) recheck access without refreshing it. Never log raw cookies or keys.

| RAIN_SESSION_STORE | Cookie | Server state |
| --- | --- | --- |
| database (default) | Random 32-byte token | SHA-256 digest, account and expiry in the selected database |
| cookie | Authenticated AES-256-GCM envelope containing account ID and expiry | Account lookup and active session fingerprints with activity and expiry in the database |

Cookie mode uses the design of an encrypted cookie store with Rain's own wire format. It is neither Rails wire-compatible nor stateless. Both stores require an active fingerprint. Authenticated HTTP activity refreshes it at most once a minute. A socket alone cannot extend it. On each resolution Rain checks suspension and loads the current account. Login and logout retire the presented cookie, and active sockets are invalidated. Store changes do not erase existing data. Returning to an earlier store or restoring an old key can re-enable unexpired sessions. Do not reuse retired keys.

Set `RAIN_SESSION_STORE=cookie` and inject a dedicated random 32-byte key encoded as 64 hexadecimal characters in `RAIN_SESSION_KEY`. Keep the same secret across restarts and instances sharing a database. For an ephemeral local run on macOS, use the following command from a migrated app.

```sh
RAIN_SESSION_STORE=cookie RAIN_SESSION_KEY="$(openssl rand -hex 32)" rain serve
```

A missing or malformed key in cookie mode or an unknown store prevents startup. Changing the key signs everyone out. There is no multi-key rotation window. Both modes use HttpOnly, SameSite=Strict and Path=/. Development uses `rain_session` and `rain_csrf`. Production sets Secure behind a local HTTPS proxy and uses the host-only names `__Host-rain_session` and `__Host-rain_csrf`. Both modes ignore the other namespace. Visiting the sign-in page with an expired session clears that cookie and creates a fresh guest seed. Session encryption uses Blood's statically linked AWS-LC AES-256-GCM backend (`crypto.awslc`); Blood and Rain remain pre-alpha.

### Request pipeline

The live listener checks Host and enforces the configured Origin on writes and WebSocket upgrades. Repeated security headers such as Cookie and X-CSRF-Token are rejected before middleware. A matched HTTP request passes through CSRF verification, `web_before(req)`, session and route policy, then the handler. Returning `.Some(response)` from the before hook short-circuits dispatch. `web_after(req, move response)` can decorate success, rejection and database error responses. Socket upgrades use the separate subscription policy. Both the listener and WebTests apply private no-store, nosniff and frame denial. Cross-Origin-Resource-Policy and Referrer-Policy default to same-origin.

Rain generates a Content-Security-Policy for HTML (`default-src 'self'`, `frame-ancestors 'none'`, `frame-src 'none'`, `object-src 'none'`, `form-action 'self'`, `img-src 'self' data: blob:`, `connect-src 'self' https: http://127.0.0.1:*`, hashed static `<style>` and `<script>` blocks, and `script-src-attr 'none'`). Inline event attributes, plug-ins, foreign form targets and base URL overrides are blocked. In production (`Cookies.secure()`), Rain also emits `Strict-Transport-Security`. Use `addEventListener` and rerun `rain views` when scripts or styles change. The compiler hashes source text before rendering. It never adds untrusted rendered strings to the policy. To set a different policy, return the header from `web_after` and review the full replacement in a browser.

GET /auth/csrf returns a JSON token. Retain the browser cookies and send the token in X-CSRF-Token on every write, including login, signup, recovery and logout. A guest uses a short-lived HttpOnly seed cookie. Once signed in the token derives from the current opaque or encrypted session cookie. Sign-in and registration clear the guest seed. Logout clears both cookies. Fetch a fresh token after each transition. In production the authenticated `/openapi.json` endpoint advertises the deployed cookie name. The local contract keeps the default name and records the deployment name in `x-rain-production-name`. The starter forms, TypeScript client and WebTests helper handle this automatically. URL-encoded native POST forms use exactly one hidden _csrf field instead. Sending both the field and header fails CSRF verification. Sign-in, registration and recovery accept up to 8,192 bytes of JSON or URL-encoded form data with no query string. JSON credential keys must be unique. Never transmit the token in a URL.

For validation, collect failures in `let fields = Validation {}` with `fields.length("title",title,1,96)` (UTF-8 bytes) or `fields.require("status",allowed,"invalid_choice")`. Return `fields.response()` when `!fields.errors.is_empty()`. The 422 JSON response carries code, message and errors with field and code. Malformed JSON is handled separately.

### Layouts, components and navigation

Run `rain views --check` to get the compiled function signatures and asset version as JSON. A stale client, template or contract makes the check fail. Regenerate with `rain views` and run `blood check` to verify the calling code. The version covers the installed runtime, templates and public contract. Run `rain migrate` for the flash table even if no application migrations are pending.

Each template returns `Markup`, a compiler-sealed wrapper around Blood's `html.Html` (`pkg/html`) that cannot be constructed from an arbitrary unescaped `str`. Bind a string with `{@title}`, a sealed `html.Url` with `{@link:Url}`, and a rendered component with `{+body}`. Use `Markup.empty()`, `view_text(s)` (for escaped text as `Markup`), `view_classes([(cls, on)])` (`html.classes`), `view_attrs()` (`html.Attrs`), `view_url(s)` / `view_local_url(s)` (for `html.Url`), `json_script(id, value)` (for `<script id="..." type="application/json">` via `html.Buffer.js_value`), `Markup.from_safe(buf.finish())`, `Markup.as_str()`, `Markup.into_safe()`, or `Markup.append` to compose values. For example, save the following as views/card.rain.

```html
<section><h2>{@title}</h2>{+body}</section>
```

Pass a compiled component with `view_card(view_logout(csrf), "Account")`. Arguments follow generated binding names in sorted order, so moving a binding preserves its position in the function signature. The compiler rejects mixed text and slot names, malformed bindings and interpolation in tags, comments, scripts and styles. Because `Markup` seals `html.Html`, untrusted strings can only enter HTML through escaped bindings or `view_text`.

For a list of cards, write each one into the same HTML buffer. The generated `append_view_card` takes the buffer first and uses the same escaping and slot types as `view_card`.

```blood
let cards = html.Buffer.new()
for task in tasks { append_view_card(mut cards, Markup.empty(), task.body) }
let content = Markup.from_safe(cards.finish())
```

The default layout takes content, flash text, runtime and title in order. Keep the rain-page and rain-flash IDs and place the runtime slot after the page. Register persistent listeners in the layout. Scripts in swapped content are not initialized automatically.

Use `render_page(req,component,title,props,content)` after authorization. Only pass client-visible props. The same renderer handles these requests.

| Request | Result |
| --- | --- |
| Browser GET | Full HTML with initial metadata available through Rain.page |
| HX-Request true | Body HTML only, without draining flash |
| X-Inertia true | JSON with component, props, URL, title, version, flash and rendered HTML |
| Accept application/json | The same JSON fields for API consumers |
| Stale X-Inertia-Version on a visit | 409 with X-Inertia-Location for a full reload |

For a JSON resource offering an optional HTML representation use `wants_fragment(req)`, `fragment_response(content)` and `private_variant(response)`. Apply the same authorization rules before negotiating the representation.

- `<a href="/projects/1" data-rain-visit>Open</a>` or `Rain.visit('/projects/1')` performs a same-origin visit with back and forward navigation. Cancel rain:render to update your own UI from event.detail. Listen for rain:page after rendering. Rain.page holds the latest metadata. This is a Rain protocol inspired by Inertia. It does not implement the official client adapter or partial prop reloads.
- `<a href="/projects" data-rain-target="#list">Refresh</a>` or `Rain.fragment('/projects','#list')` requests HTML. Choose replace, append, prepend or refresh with data-mode or a third argument. The newest request for a target wins. A fourth argument can check whether the result is still current. A successful update emits rain:fragment.
- For repeated GETs, authorize and render the current HTML before returning `refresh_fragment(req,content)` from the HTML branch. Call `Rain.fragment('/projects','#list','refresh')`. Rain keeps a digest per target and URL in memory. On an exact repeat the server returns 204 and no body. The helper returns false and keeps the current DOM, including focus and client-side decorations. A cleared target, changed URL or changed HTML gets a full replacement. Use replace to reset local edits. This saves transfer and DOM work. It still runs authorization, SQL and rendering.
- If the document already contains that exact fragment, include `fragment_digest(content)` in a client-visible page prop. Immediately after mounting the server HTML call `Rain.seedFragment('/projects','#list',Rain.page.props.list_digest)` and then refresh as usual. This can save the first duplicate transfer too. Use the exact GET URL, including any cursor. Digesting the page slot adds CPU work even when JavaScript is disabled.
- Use a native POST form with a compiled csrf_field slot. Parse URL-encoded fields with `form_fields(req)` and use `form_value(pairs, name)` for a scalar. It returns `.None` for missing or repeated values. Validate each field and derive identities from the session. Return a 303 to an application-owned URL on success. Keep same-origin referrers enabled for native posts.
- Add data-rain-form when the action also accepts JSON. Rain.submit sends a fresh CSRF header and flat string fields. Use data-redirect for full navigation or data-visit for an in-page visit. Handle rain:success or rain:error for custom behavior. The default handler marks invalid controls and fills the form's role=alert. Files, repeated names and nested JSON require a custom handler.
- Set a one-time message with `set_flash(flash_key(req),message)?` before redirecting. The latest message wins per session or guest seed. On SQLite a missing flash needs only a read. Consuming an existing message still uses an atomic delete. The next page GET or visit consumes it. Messages expire in five minutes and are limited to 1024 bytes. `Rain.announce(message)` displays local feedback without persistence.

### Typed routing and clients

The public web.json contract drives `rain views`. Each HTTP operation gets a `WebRoute` variant named Op_ followed by its operationId. Use `match typed_route(req)` in `web_allowed` and `web_action` (it returns None for undocumented operations and invalid path IDs). For example, an operationId of readThrough at PUT /rooms/{id}/read produces `.Op_readThrough(id)` with an i64. Put `"x-rain-route": true` on every custom operation in web.json to mount it on the web router (internal model CRUD endpoints are not mounted automatically in web apps; only `/`, `/openapi.json`, `/auth/*`, `/live/{topic}` and `x-rain-route: true` routes are mounted). Declaring a route grants no access. Run `rain graph --check` to verify per-route compiler-backed dispatch, authorization, and `write_once` evidence.

```sh
rain views
rain views --check
rain client --check
rain test --json
```

Web generation writes `gen/rain_views.blood` and `gen/rain_client.ts`. In a plain CRUD app use `rain client` explicitly after model changes. Commit generated files. Both checks return JSON and fail on drift. The TypeScript module exposes `paths`, `api` and `RainError` with status and data. It uses same-origin fetch and native WebSocket. Vue, React and Svelte can import it directly. This example assumes the app exposes room_messages and readThrough.

```ts
import { api, paths } from './rain_client'
const address = paths.room_messages(7)
const messages = await api.room_messages(7)
if (messages.length) await api.readThrough(7, { message_id: messages[0].id })
```

The supported OpenAPI subset covers GET, POST, PUT, DELETE, literal path segments, one positive integer {id}, the built-in live topic, JSON objects, required and optional fields, arrays, string enums and local references. For an optional HTML refresh on a JSON route, document `X-Rain-Fragment` as a header with `required: false` and a string schema, plus a 204 response. JSON clients omit it. Keep the header out of logs and URLs. Missing response types become unknown. The client checks path IDs for JS safe integer range. Response types are compile-time declarations. Use server validation for untrusted input. This is a browser client, without a frontend framework dependency or an Inertia protocol implementation.

### Retry writes safely

For JSON POSTs and their native forms, [write receipts](WRITES.md) let you retry a lost response for 24 hours. Inspect `rain context route OPERATION_ID` for `x-rain-idempotency`. A client generates one `newWriteKey()` per intent. The server calls `write_once` inside the authorized transaction and responds with `write_response(req, outcome)` (201) or `write_response_status(req, outcome, 200u16)` for non-201 state transitions. For one-time secret creation routes that redact the secret on replay, declare `"x-rain-idempotency-secret": true` (or `secret_response: true` in `add_slice`) so `rain audit` verifies `Idempotency-Replayed: true` and matching status without requiring identical secret bytes. Ember uses this for messages so a retry cannot duplicate search entries, alerts or queued work.

## Queries, validation and transactional jobs

Run `rain inspect` for the model inventory, relationships and job commands. In the starter schema above, use typed methods with bound values inside a function with sql.Db and sql.Error.

```blood
let q = TaskQuery {}
q.eq_project_id(project_id)
q.order_id(true)
q.page(50)?
let total = q.count()?
let tasks = q.all()?
let creators = preload_tasks_creator_id(tasks)?
```

Filters combine with AND. Numeric fields also support gt and lt. Count ignores pagination. First respects offset. Pages accept 1–1000 rows. Use `preload_tasks_by_project_id(projects)` for grouped children. Both directions use bound IN queries in batches of 400. Scope the input and authorize related records before serialization.

Use `filter` for a bound SQL predicate. Rain groups it in parentheses before combining it with other filters. Use `select` to embed the query in a larger statement without a separate fetch. For example, given an authorized project and a cursor, this query gets its newest matching tasks before joining the creators.

```blood
let q = TaskQuery {}
q.eq_project_id(project_id)
q.filter(sql"id < $cursor")
q.order_id(true)
q.page(50)?
let page = q.select()
let creators = sql"SELECT u.* FROM ($page) t JOIN users u ON u.id=t.creator_id ORDER BY t.id DESC".query_as<User>()?
```

Keep authorization predicates inside the page query, bind request values through SQL templates and specify the final order on the outer query. For frequent latest-by-project reads, preview `rain generate index Task project_id id --dry-run --brief`. Remove both flags to append the non-unique index, review `rain plan` and run `rain migrate`. Indexes cost disk space and extra work on writes. Measure before adding one.

Edit `validate_model` in models.blood. Match `.ForTask(draft)` and call `errors.length("body",draft.body.trim(),1,4096)` or `errors.require`. Draft validation feeds generated saves and field-level HTTP 422 errors. Preserve database constraints for race safety. Use `insert_all_tasks` for a standalone atomic batch.

To make a write and job indivisible, use Blood's transaction provider. Define the corresponding handler in jobs.blood before enqueueing.

```blood
sql.tx_write(|mut tx: sql.Tx| {
    provide { sql.InTx(tx.id()) } {
        let .Some(task) = save_tasks(.None,draft)? else { fail sql.Error.Internal }
        let _ = enqueue(JobSpec {
            worker:"index_task", key:std.text.show(task.id), args:std.json.encode(task.id),
        },now)?
    }
})?
```

Use Unix seconds for now. Keep application code in models.blood and jobs.blood. Compare generated code with `rain models --source` and `rain jobs --source`. See [development, release and queue operations](OPERATIONS.md).

## Databases and releases

Leave both database variables unset for SQLite at rain.db. Set RAIN_DB for another SQLite file or, with `--postgres`, inject RAIN_DATABASE_URL for PostgreSQL. Supplying both fails. This chooses a database for the entire process, including sessions, migrations and jobs. It does not move existing data. Use `rain plan` for SQLite SQL and `rain plan --postgres` for PostgreSQL SQL.

Use `rain runtime --check` for an inventory of generated runtime hashes and app-owned files, or `rain upgrade [--dry-run]` to atomically refresh generated runtime files while preserving migration history. Review main.blood separately with `rain entrypoint --source`, as custom entrypoints are allowed. Run `rain deploy` in a web app to generate Linux service units and example settings. Run `rain release` on the target platform to check those files, verify generated code, test and build. It prints a JSON manifest. Use `rain ready` and `rain metrics` to inspect a running installation's database. See [operations](OPERATIONS.md) for setup, request events and limits.

## Files and full-text search

Enable `--storage`, install `rain web` and run `rain migrate`. The web layer creates file storage, recent searches and an index in the selected database. Use `rain content` for the JSON limits and `rain content --source` to compare the runtime with rain_content.blood. These helpers do not publish routes or authorize access automatically.

### Attach a file

Files live in the application database by default. See [Storage](STORAGE.md) for custom adapters, private S3 buckets, direct browser uploads, resumable 32 MiB uploads, background image variants and cleanup. Use `rain storage explain` to inspect partial uploads and image jobs.

Give a custom POST operation in web.json an application/octet-stream request body and a required X-Rain-Filename header. Use the percent-encoded UTF-8 basename. The generated TypeScript method accepts a browser File and adds the filename and CSRF headers. Give the download GET operation an application/octet-stream response for a typed Blob result. Run `rain views` to regenerate server bindings and client. Check the authenticated user's right to write before saving.

```blood
let name = upload_name(req) ?? return http.Response.empty(422)
let file = prepare_file(name,req.body_bytes())?
// Inside sql.InTx, recheck permission and create the parent record before attaching
attach("documents",record.id,file)?
index_text("documents",record.id,name)?
```

Use a stable app-defined space and a positive record ID. One file fits each space and ID pair. The body is raw bytes. This buffered transport supports 1 byte through 2 MiB per file. Empty names, dot-prefixed names, path separators, ASCII control characters and names over 180 bytes are rejected. Set storage quotas and abuse controls before opening uploads to strangers. There is no content scanning, multipart parser or streaming backend.

Check read access to the parent record on every request. `download("documents",id)?` verifies SHA-256 before returning an attachment with its encoded filename. The filename and MIME type are untrusted. Never use a client filename as a filesystem path or render its contents as trusted HTML. Use `detach` and `unindex` in your deletion transaction. Back up the database and any external originals together.

### Search within policy

Index the final plain text on creation and edits in the same transaction. Use `matching_ids` as a subquery with permission predicates applied before pagination.

```blood
let matches = matching_ids("documents",query)?
let rows = sql"SELECT * FROM documents WHERE owner_id=$account AND id IN ($matches) ORDER BY id DESC LIMIT 100".query_as<Document>()?
```

Validate with `search_terms` first. Input is limited to 200 bytes and 16 terms. Words are matched together and operator words are treated as data. SQLite uses FTS5 with external content. PostgreSQL uses a GIN expression index with the simple dictionary. Tokenization and accents can differ between engines. Neither engine extracts text inside binary files. Apps can call `remember_search`, `recent_searches` and `clear_searches` with a session-derived account ID. The ten most recent distinct phrases are kept. Avoid sending search phrases to access logs.

## Verifying a change

Run `rain verify --plan` to see the applicable checks without executing the app or tests. Run `rain verify` before handing off a change. It checks the generated runtime, the web views and client together, installed deploy templates, tests and Blood type checking. Plain CRUD projects check their generated client when present. Commit package.lock first. Full verification runs project tests and uses the Blood build cache. It does not migrate the database, regenerate sources, build a release or start services.

```sh
rain verify --plan views/chat.rain
rain verify rain_client.ts
rain verify deploy/Caddyfile.example
rain verify
```

Use project-relative paths. Explicit client or deploy changes can skip compilation. Template changes still run tests and type checking. Unknown paths select the full set. Paths are hints supplied by the caller, never a scan of the Git diff. Inspect the ran array and exit status. The first failure stops the run. Use rain runtime --check for hash details or rain test --json for a full failing test report.

## Compare a public API before regenerating clients

From a trusted baseline checkout, save `rain routes > before.json`. In the proposed checkout run `rain client --compare before.json` with the baseline file available. This reads the two public OpenAPI contracts, generates their client signatures in memory and reports operation IDs and changed dimensions. No code is written. Follow with `rain client --check` to check the checked-in TypeScript.

Additions alone exit zero. A removed operation or a change to its path, method, argument types, result type or selected success status exits one for review. A rename appears as removal and addition. The report includes counts, up to 32 operations and an omitted count. Use the same Rain version and project type on both sides.

This is a conservative comparison of generated signatures. Reordered properties or enum values may need review. Changes outside those signatures, including permissions, validation constraints, other response statuses, schemas represented as unknown and runtime behavior, need separate tests. Only use trusted project contracts.

### Authenticated files

For a private file route, add `std.sys.Fs` to the needs of your app's
`web_action`. Check access in `web_allowed` and resolve the authorized record
to a trusted root and URL-encoded relative file path in the action.
`http.serve_file(std.path.OsPath.from_str(root), path, req, http.FileOptions { index: .None, cache_control: .Some("private, no-store") })`
handles conditional GET and single byte ranges. Keep symlinks forbidden and
use a directory tree that untrusted writers cannot replace. The default
buffer limit is 16 MiB per selected range. Larger selections return 413.
Tests use MemFs. Existing handlers can keep their current capabilities.

### HTML deep links, string path parameters, and public CORS routes

Add a top-level `x-rain-pages` array to `web.json`, for example
`["/shelf","/albums/{id}","/status/{slug}"]`. Run `rain views` and `rain client`.
These GET paths run `web_page` with the same optional principal, cookies and CSRF
handling as the home page. Both `x-rain-pages` and `x-rain-route` paths accept
positive-integer `{id}` and validated string parameters (e.g. `{slug}` with
`schema.type: "string"`). Unknown `x-rain-*` keys are rejected with the offending
path, method, and reason. For read-only public JSON endpoints (status badges,
public feeds), set `"x-rain-auth": "public"` (with optional `"x-rain-cors": true`
for `Access-Control-Allow-Origin: *`) on a `GET` route and implement
`web_public_action(req)` in `web_app.blood`. Page aliases and public routes never
grant `Authorized`. Keep private data in authorized actions.

### External workers & schema options

External queues declared in `external_queues()` run `perform_external_job(job, now)`
outside any SQL transaction with `http.Client`, `tls.Tls`, `crypto.Crypto`,
`std.sys.Dns`, `std.sys.Random`, `std.sys.Fs`, `std.sys.Net`, `std.sys.Process`,
and `std.sys.Env`. Run `jobs worker QUEUE --concurrency N` (`1..64`) or call
`claim_next_jobs(queue, now, limit)` for batch I/O workers (`RAIN_WORKER_ALLOW_HTTP=1` enables public HTTP, `RAIN_WORKER_ALLOW_PRIVATE_IPS=1` enables private IPs, and `RAIN_WORKER_ALLOW_LOCAL=1` enables both for local testing).

New models use English pluralization recorded in `rain.schema` (e.g., `Delivery` →
`deliveries`) while preserving legacy table names and migration checksums. Columns
support `?` for nullable types (`resolved_at:integer?` → `Option<i64>`), and foreign
keys support `:cascade` (`monitor_id:Monitor:cascade`) and `?:set_null`
(`parent_id:Monitor?:set_null`).

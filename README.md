# Rain

An agent-first web framework for [Blood](https://github.com/anomalyco/blood). Rain generates typed SQLite-backed APIs, a migration history, OpenAPI 3.1 and isolated HTTP tests. The CLI and generated server are written in Blood.

## Start with an API

Install Blood 0.0.22 and put `blood` on your PATH. From this checkout on macOS or Linux, build the CLI and create an app outside the repository.

```sh
mkdir -p "$HOME/.local/bin"
blood build -o "$HOME/.local/bin/rain"
export PATH="$HOME/.local/bin:$PATH"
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
| GET /tasks | First 100 tasks by id |
| POST /tasks | Create a task |
| GET, PUT, DELETE /tasks/1 | Read, fully replace or delete |
| GET /projects/1/tasks | Latest 100 tasks in project 1, newest first |
| GET /tasks/1/relationships/creator_id | The user who created task 1 |
| GET /openapi.json | Same document as `rain routes` |

`rain inspect` lists exact paths and typed functions including `tasks_by_project_id` and `parent_tasks_creator_id`. Call them from any Blood function with `needs { sql.Db }`. The second reference to the same parent gets a `/by_FIELD` suffix on its collection path.

## Agent workflow

1. Read the app's AGENTS.md and .agents/skills/rain/SKILL.md. Run `rain help`, `rain inspect` and `rain routes` for JSON discovery.
2. Append `--dry-run` to any generator to preview SQL and the resulting API. Apply one change at a time. An identical command is a no-op. Rain rejects conflicting definitions and changes to generated source.
3. Run `rain plan` for the ordered SQL and `rain status` for applied and pending counts. The first test or database command resolves Blood packages if package.lock is absent. Commit that lockfile.
4. Run `rain test --json`. Check exit codes before parsing output. Tests use in-memory SQLite and send HTTP through the router. Run `blood check` to cover untested paths.
5. Back up rain.db before migration. Run one migrator at a time. Each pending version and its checksum commit in one transaction. A failure rolls back that version. Earlier successful versions remain. Migrate again to resume. The server refuses pending migrations.
6. Edit main.blood or your own files in namespace app. Commit rain_generated.blood intact. Its first line records the change history. Rain regenerates it atomically from that log.

## Migration limits

Rain 0.2 supports forward-only table creation, scalar column additions and unique indexes. Added columns backfill with zero or an empty string. Define required references when creating a table. Review uniqueness against existing data first. No automatic down migrations, arbitrary SQL editing or schema introspection. Checksums verify migration history, not manual changes to live tables.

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

- POST JSON with `name` and `password` to /auth/register or /auth/login. Passwords must be 12–256 bytes. GET /auth/me reads the current principal. POST /auth/logout revokes the session. Send Origin http://127.0.0.1:3000 on writes and WebSocket upgrades. Use the session cookie, and never put credentials in a URL.
- Web apps **deny model routes by default**. In web_app.blood implement web_allowed for specific operations, web_action for server-owned fields and web_subscribe for each channel. web_registered runs inside the registration transaction. Edit web.json alongside the policy. This document drives both rain routes and the authenticated /openapi.json response. rain inspect also lists internal model operations. Those are distinct from public routes.
- Connect a browser WebSocket to /live/{topic}. The default policy permits the signed-in user's numeric id. Call Live.publish(topic) after committing changes. A changed event on connection or update means the client should fetch authorized data over HTTP. Notifications can coalesce. The channel handles control frames and only delivers server notifications. Use HTTP for mutations. Clients must reconnect after disconnects.
- Run `rain test --json` and test the live server. The generated CRUD tests exercise model operations in isolation and bypass the web policy. Test access rules separately.

### Restrict audiences and test policies

Inside a generated web app, use `can_manage(Access { audience, owner, member })` to require a participating owner. Choose `.Open` for a public directory, `.Restricted` for selected accounts and `.Fixed` for a group whose membership cannot be changed. Enforce read permissions in the database query and independently in web_subscribe. Rain does not infer model permissions from a field name.

`account_set(actor.id, selected)` returns a sorted, distinct vector including the actor, or None for nonpositive ids or over 256 selected entries. Validate the accounts against your database. Encode the result as JSON for a stable unique key and perform lookup and creation inside one write transaction.

For an audience change, call `Live.notify(account_id)` for each affected account after commit. Only that account's authenticated /live/me sockets receive the change event. This channel is separate from numeric topics. Publish to the affected numeric topic as well to recheck its current subscribers.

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

WebTests uses in-memory SQLite and the same cookie lookup, routes and application policy as the listening server. Use `as_user(cookie, method, path, body)` for JSON writes. The adapter skips the network, host/origin validation and WebSocket framing. Test those with browser sessions. `rain web --source` prints the current runtime to stdout so agents can diff it against an installed rain_web.blood without changing files.

## Views

Put trusted HTML in views/*.rain. A file named home.rain containing `<h1>Hello, {@name}</h1>` compiles to `view_home(name)`. Each distinct binding becomes a string parameter in order of first appearance. Rain escapes values in text nodes. Bindings inside tags, comments, script and style are rejected. Use Blood functions for logic. There is no arbitrary expression evaluation or raw insertion from user input.

`rain views` writes rain_views.blood. `rain views --check` reports stale files without rewriting them. Test and serve refresh the generated file. Commit the sources and output together. This is a small context scanner, not a full HTML parser. Inspired by [Herb](https://herb-tools.dev/) and [HEEx](https://hexdocs.pm/phoenix_live_view/Phoenix.Component.html).

## Local development boundary

The server uses Blood's unaudited Argon2id and WebSocket helpers on plain loopback HTTP. Sessions use 32 random bytes, hashed storage, HttpOnly SameSite=Strict cookies and an eight-hour lifetime. Login and registration share a limit of 30 attempts per process per minute. The socket hub supports up to 256 local connections and checks session and topic authorization on updates and periodically. No TLS, distributed fanout, password recovery or production hardening. Use disposable credentials and keep the server local.

See [AGENTS.md](AGENTS.md) for development and verification commands.

## Activity and notification delivery

Run `rain migrate` to install the runtime tables alongside sessions. They are idempotent web infrastructure outside the app migration count. Use the same application service for server-rendered pages and JSON clients.

1. Register extra endpoints in `web_routes(mut b)` using unique route IDs from 1000000. Authorize the session and topic in `web_allowed`. Implement the handler in `web_action`, document it in web.json and compile with `rain views`.
2. In the write transaction, call `record_activity(recipient, topic, event_id, actor, targeted, fallback)` for each authorized recipient. Use increasing positive IDs within a topic. The actor is skipped. Delivery is idempotent. Choose everything, mentions (targeted events only) or nothing. The pending table stores IDs and an alert flag. It grows with unread events times recipients.
3. After commit call `Live.notify(recipient)`. Treat the socket as an invalidation. Fetch `activity(account, topic, fallback)` on connect, change and reconnect. It returns unread, alerts, first_id, latest_id and preference. Derive account from the session. Verify access even when the client already holds a live connection.
4. Validate that the acknowledged event belongs to the topic. In a write transaction call `read_through(account, topic, event_id)`. Earlier acknowledgements cannot erase newer activity. Use `set_preference(account, topic, value)` for future deliveries. Call `forget_activity(account, topic)` in the transaction removing access.
5. For a dual-format endpoint, branch on `wants_fragment(req)` (HX-Request true or text/html first in Accept). Render a compiled, escaped view for HTML and a typed response for JSON. Wrap both with `private_variant` to set Vary. The listener sends private, no-store. Same-origin SPA clients use the session cookie and fetch JSON. No frontend runtime is required. This is a small opt-in convention, without full media negotiation or an Inertia protocol adapter.

### Session boundary

An opaque cookie identifies a server-side SQLite row. Every sign-in issues a fresh token and invalidates the previous browser session. Logout deletes the row and disconnects matching peers. Only the SHA-256 digest of the token is stored. The cookie is a bearer credential. Keep it out of client storage, logs and URLs. Local HTTP omits Secure. Production use requires a reviewed HTTPS deployment and cookie, origin, CSRF, expiry and rate-limit policies. The runtime has no production mode.

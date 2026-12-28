# Rain contributor guide

Rain is a standalone Blood 0.0.25 application. Work from this checkout, outside the compiler workspace.

- Run `blood test` after edits. Finish with `blood check`, `blood lint` and `blood build -o /tmp/rain`.
- Use a new temporary directory outside this repository for each generated app. Check `rain new demo`, then run `rain test --json`, `rain status`, `rain migrate` twice, `blood check` and `blood lint main.blood rain_generated.blood` inside it.
- Run `scripts/test-apps.sh` to do these steps in fresh CRUD and web apps. The runtimes are embedded as text, so `blood test` in this repository does not compile or test them. Pass `crud` or `web` to run one app. A failed run keeps its apps and logs.
- Keep help, the generated skill and the OpenAPI contract in sync with behavior. Emit machine-readable stdout for discovery and changes. Treat CLI exit codes as authoritative.
- Generate SQL identifiers only from validated names. Bind request data. Preserve committed migration SQL and forward order. Never delete a database to work around a failing migration.
- Keep the CLI in Blood.
- main.blood dispatches commands. schema.blood projects the history and plans SQL. generate.blood emits model operations and routes. templates.blood contains the app shell.

- Test web changes in a fresh app with `rain web`, `rain views --check`, `rain test --json` and `rain migrate`. Keep app-specific policies and interfaces out of the framework.
- views.blood compiles trusted template files. web.blood contains the generated Blood runtime, default policy, OpenAPI paths and starter views. Maintain the public web.json separately from the internal model inventory.

- For changes to the web runtime, check `rain web --source` against the generated rain_web.blood. Test the WebTests adapter with isolated sessions. Check numeric and personal WebSocket permissions in a live app.
- client.blood generates typed server routes and the same-origin TypeScript module. Check the public contract with rain views --check and rain client --check. Verify plain CRUD clients separately. Never generate web clients from the private model inventory.
- Exercise both RAIN_SESSION_STORE providers with temporary credentials. Keep keys and cookies out of logs. Test missing CSRF, session rotation and copied-cookie revocation with live HTTP and WebSockets.
- Rendering lives in views.blood and web.blood. Keep layout, slot safety, browser helpers, form media types and render_page in sync. Test native form redirects with JavaScript disabled and enhanced navigation with it enabled. Verify rain views --check signatures and version in a fresh app.
- orm.blood generates typed queries, batches, validation and relationship preloads. jobs.blood emits the durable runtime and editable handlers. Verify rollback, stale claims, retries and schedule deduplication. Check rain jobs --source, rain models --source and rain build. Exercise rain dev and separate release workers against disposable databases per OPERATIONS.md.
- Preserve SQLite migration strings exactly. Test rain plan --postgres and a fresh PostgreSQL migration twice. Check queue concurrency, filtered metrics and probes under ledger drift. Keep logs free of request data and database URLs. Verify rain deploy --check and rain release with a fresh web app. Do not install generated units on the developer machine.
- content.blood generates rain_content.blood. Keep rain content, the binary OpenAPI bindings and server byte limit consistent. Exercise raw bytes, size boundaries, digest checks and search on both engines. Application policy must scope every read before pagination.
- storage.blood generates the adapter contract and app registry. Run `rain content`, compare `rain storage --source` with rain_storage.blood, and test fresh database installs and direct PUTs against a disposable private bucket. Verify expiry, replay, cleanup and cached variant authorization. Never log grant URLs or tokens.
- Inspect `rain storage explain` for interrupted uploads and `rain storage explain SPACE ID` for preview state. Check `rain jobs health images`. Test resume after a lost acknowledgement, removal, expiry and rollback. Verify 202 before worker execution and cached responses after. Treat X-Rain-Upload as a secret.
- Debugging lives in debug.blood. Compare rain debug --source to rain_debug.blood and preserve the editable app fixture. Test both tracing modes, early job attempts, redaction, retention and replay with a disposable database. Run an exported --test case with blood test.
- Inspect rain status for runtime.pending even when model pending is zero. Compare rain entrypoint --source with main.blood and review web_backfill before migration. Test registration policy, expiry, suspension and socket invalidation with disposable accounts. Never print invitation secrets in diagnostics.
- Check rain runtime --check and review entrypoint drift. Record live_change(topics,accounts) inside the database transaction. Test two listeners on separate RAIN_PORT values with the same database, including denied subscriptions and membership removal. Check rain storage verify on an isolated restore.
- Keep context.blood and test_report.blood projections bounded. Exercise `rain context find`, exact selectors, pagination, stale generated files, test listing, `--affected`, `--brief --detail`, filtered passes, failures, compiler refusals and zero matches. Use separate project guide and on-demand skill text. Confirm previews are read-only and full reports remain available. See AGENT_WORKFLOWS.md.
- Keep `devbin.blood` (`.blood/rain-dev` cache), `intent.blood` (typed schemas, collections, `add_slice`), `views.blood` (`slice_allowed`/`slice_action`), `callees.blood` (slice traversal), `debug.blood` (`probe`, `audit`), `web.blood` (`Authorized` service), and `mcp.blood` (`rain try`, `rain mcp`) in sync with `HELP_TEXT`, `SKILL_TEXT`, `README.md`, `AGENT_WORKFLOWS.md`, and `DEBUGGING.md`.

## Runtime features

Run `rain features` first. New apps store `[]` in `rain.features` for SQLite only. A missing file selects the full runtime. Imports and environment variables never enable code.

`rain new studio --postgres --images` records `["--postgres","--images"]`. SQLite stays available. `--storage` adds uploads and search. Both `--s3` and `--images` imply storage.

`rain features set --postgres --images` replaces **all** flags. Bare `rain features set` resets to SQLite only. Preserve deployed providers and workers. Use the command on a clean scaffold. Commit the config, manifest, lock and regenerated sources together. Review deployment settings, migrate the intended database with approval, then run `rain verify`.

See [Scaling](SCALING.md) for CPU threads, bounded admission, PostgreSQL replicas and multi-host rollout. Keep replica templates out of SQLite-only scaffolds. Follow board-rain/LOAD.md for slow clients, two-host checks and database failover. Use disposable fixtures only.

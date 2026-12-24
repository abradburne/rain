# Rain contributor guide

Rain is a standalone Blood 0.0.22 application. Work from this checkout, outside the compiler workspace.

- Run `blood test` after edits. Finish with `blood check`, `blood lint` and `blood build -o /tmp/rain`.
- Use a new temporary directory outside this repository for each generated app. Check `rain new demo --chat`, then run `rain test --json`, `rain status`, `rain migrate` twice, `blood check` and `blood lint main.blood rain_generated.blood chat.blood` inside it.
- Keep help, the generated skill and the OpenAPI contract in sync with behavior. Emit machine-readable stdout for discovery and changes. Treat CLI exit codes as authoritative.
- Generate SQL identifiers only from validated names. Bind request data. Preserve committed migration SQL and forward order. Never delete a database to work around a failing migration.
- Keep the CLI in Blood. The browser client in chat.blood ships as inline HTML, CSS and JavaScript. Never interpolate chat content into HTML.
- main.blood dispatches commands. schema.blood projects the history and plans SQL. generate.blood emits model operations and routes. templates.blood contains the app shell. chat.blood provides the optional Ember starter.

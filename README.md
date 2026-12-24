# Rain

Rain 0.1.0 generates local SQLite-backed HTTP APIs in Blood 0.0.22. The generator and the apps it creates are written in Blood. Generated apps need Blood and their locked dependencies to build. They run without the Rain CLI once compiled.

## First app

From the Blood checkout, build with `blood build rain.main -o /tmp/rain` and add the executable to your PATH. Create apps outside any Blood workspace so the app owns its package and lockfile.

```sh
cd ~
rain new dining
cd dining
rain generate model Restaurant name:string seats:integer open:boolean --dry-run
rain generate model Restaurant name:string seats:integer open:boolean
rain test --json
rain migrate
rain serve
```

Open [the resource index](http://127.0.0.1:3000/) or try a request in another terminal.

```sh
curl -i http://127.0.0.1:3000/restaurants \
  -H 'Content-Type: application/json' \
  -d '{"name":"Juniper","seats":48,"open":true}'
curl http://127.0.0.1:3000/restaurants/1
```

## Agent workflow

- Start with `rain help` for the JSON command inventory and `rain inspect` for the current model declarations. Each new app includes AGENTS.md, a CLAUDE.md reference and .agents/skills/rain/SKILL.md.
- Preview with `--dry-run`. The response includes the proposed table creation code and a contract for the new resource. No files change.
- Apply one generation command at a time. Rain validates the whole declaration and replaces rain_generated.blood atomically. Identical requests are safe to replay. Conflicts and hand edits return nonzero. Inspect the diff before restoring any edits.
- `rain routes` emits the same OpenAPI 3.1 resource document served at /openapi.json. Input schemas include examples. GET lists up to 100 rows in id order. POST creates a row. GET, PUT and DELETE use /resource/{id}. PUT requires every field.
- `rain test --json` forwards Blood's test report. Check the exit status first. The first test, migration or server run resolves dependencies if the lockfile is absent. Commit package.lock. Generated lifecycle tests send wire-format HTTP through the router against in-memory SQLite. They never use rain.db.
- To extend the app, edit main.blood or add files in namespace app. Use the generated typed domain operations directly with sql.Db. For Restaurant these are list_restaurants, find_restaurants, save_restaurants and delete_restaurants. Pass .None to save for creation or .Some(id) for replacement.

## Scope

Use singular PascalCase model names. Rain lowercases the name and appends s without inflection. Draft-prefixed names are reserved. Declare 1–32 lowercase fields using string, integer, float or boolean. The id is generated. Migration creates missing tables only. Existing tables are neither altered nor checked for drift. Back up the database before schema work.

For local experiments only. The server binds to loopback port 3000. There is no authentication, access control or TLS. Blood is pre-alpha. Keep generated applications off public networks.

## Framework checks

From the Blood checkout run `blood test apps/rain/`, `blood check apps/rain/` and `blood lint apps/rain/`. After changing templates, build the CLI and test a fresh app as above. The generator compares its output byte for byte with the existing generated file, so template changes require an explicit upgrade for older apps.

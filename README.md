# Rain

An agent-first web framework for [Blood](https://github.com/anomalyco/blood). Rain generates typed SQLite-backed APIs, a migration history, OpenAPI 3.1 and isolated HTTP tests. The CLI and generated server are written in Blood.

## Start with a chat app

Install Blood 0.0.22 and put `blood` on your PATH. From this checkout on macOS or Linux, build the CLI and create an app outside the repository.

```sh
mkdir -p "$HOME/.local/bin"
blood build -o "$HOME/.local/bin/rain"
export PATH="$HOME/.local/bin:$PATH"
cd ~
rain new ember --chat
cd ember
rain inspect
rain test --json
rain status
rain migrate
rain serve
```

Visit [localhost](http://127.0.0.1:3000/), create a local profile and a room, then open another tab, create a second profile and join the room. Enter sends a message. Shift+Enter inserts a line break.

**Ember is a local prototype** inspired by [Basecamp Campfire](https://github.com/basecamp/once-campfire). Eight migrations create users, rooms, unique memberships and messages, then add a timestamp. The browser polls every 2.5 seconds and shows the newest 100 messages per room. Profiles are selectable. Joining controls the composer in the UI only. The API has no authentication or authorization. Anyone with access can read or change all data. No private rooms, attachments, push or WebSockets yet. Keep this on loopback with test data.

## Build your own API

```sh
cd ~
rain new studio
cd studio
rain generate model User name:string
rain generate model Room name:string creator_id:User
rain generate model Membership room_id:Room user_id:User
rain generate unique Membership room_id user_id
rain generate model Message room_id:Room creator_id:User body:string
rain generate add Message sent_at:integer --dry-run
rain generate add Message sent_at:integer
rain plan
rain test --json
rain migrate
rain serve
```

Use singular PascalCase names. Table and collection names lowercase the model and append s. Fields start with a lowercase letter and accept lowercase letters, digits and underscores. Declare 1–32 fields. All are required. Rain assigns integer ids. Scalar types are `string`, `integer`, `boolean` and `float`. A field like `creator_id:User` targets an earlier model and generates an indexed foreign key. Deleting a referenced parent fails with HTTP 409. A membership is a join model with a composite unique index.

| Request | Result |
| --- | --- |
| GET /messages | First 100 messages by id |
| POST /messages | Create a message |
| GET, PUT, DELETE /messages/1 | Read, fully replace or delete |
| GET /rooms/1/messages | Latest 100 messages in room 1, newest first |
| GET /messages/1/relationships/creator_id | The user who wrote message 1 |
| GET /openapi.json | Same document as `rain routes` |

`rain inspect` lists exact paths and typed functions including `messages_by_room_id` and `parent_messages_creator_id`. Call them from any Blood function with `needs { sql.Db }`. The second reference to the same parent gets a `/by_FIELD` suffix on its collection path.

## Agent workflow

1. Read the app's AGENTS.md and .agents/skills/rain/SKILL.md. Run `rain help`, `rain inspect` and `rain routes` for JSON discovery.
2. Append `--dry-run` to any generator to preview SQL and the resulting API. Apply one change at a time. An identical command is a no-op. Rain rejects conflicting definitions and changes to generated source.
3. Run `rain plan` for the ordered SQL and `rain status` for applied and pending counts. The first test or database command resolves Blood packages if package.lock is absent. Commit that lockfile.
4. Run `rain test --json`. Check exit codes before parsing output. Tests use in-memory SQLite and send HTTP through the router. Run `blood check` to cover untested paths.
5. Back up rain.db before migration. Run one migrator at a time. Each pending version and its checksum commit in one transaction. A failure rolls back that version. Earlier successful versions remain. Migrate again to resume. The server refuses pending migrations.
6. Edit main.blood, chat.blood or your own files in namespace app. Commit rain_generated.blood intact. Its first line records the change history. Rain regenerates it atomically from that log.

## Migration limits

Rain 0.2 supports forward-only table creation, scalar column additions and unique indexes. Added columns backfill with zero or an empty string. Define required references when creating a table. Review uniqueness against existing data first. No automatic down migrations, arbitrary SQL editing or schema introspection. Checksums verify migration history, not manual changes to live tables.

Rain 0.1 apps have no migration ledger. This release refuses to rewrite them. Keep their source, executable and database, and use a separate directory for new apps. There is no automatic data import. The framework and Blood are pre-alpha.

See [AGENTS.md](AGENTS.md) for development and verification commands.

#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:-/tmp/rain-eval-005}"
rm -rf "$ROOT"
mkdir -p "$ROOT"

echo "==> Rain version:"
rain version

scaffold() {
  local name="$1"
  shift
  local dir="$ROOT/$name"
  echo "==> Scaffolding $dir ($*)"
  (
    cd "$ROOT"
    rain new "$name" "$@" >/dev/null
    cd "$dir"
    rain web >/dev/null
    blood pkg lock >/dev/null
  )
}

# 1. Comments + permissions (lean SQLite)
scaffold eval_comments

# 2. Full-text search (--storage enables Rain content/search runtime)
scaffold eval_fts --storage

# 3. Invitation workflow (lean SQLite)
scaffold eval_invites

# 4. Performance regression (N+1) diagnosis & fix — seed a Project + Task app
scaffold eval_perf
(
  cd "$ROOT/eval_perf"
  rain intent apply '[{"op":"add_model","name":"Project","fields":["name:string","owner_id:integer"]},{"op":"add_model","name":"Task","fields":["project_id:Project","title:string","done:boolean"]},{"op":"add_slice","method":"get","path":"/projects/{id}/tasks","id":"listProjectTasks","res_model":"Task","collection":true,"sort":["-id"],"policy":"authenticated"}]' >/dev/null
)

# 5. Non-breaking feature addition — seed an existing Task app + save before.json baseline
scaffold eval_nonbreaking
(
  cd "$ROOT/eval_nonbreaking"
  rain intent apply '[{"op":"add_model","name":"Task","fields":["title:string","status:string","owner_id:integer"]},{"op":"add_slice","method":"get","path":"/tasks","id":"listTasks","res_model":"Task","collection":true,"sort":["-id"],"policy":"authenticated"},{"op":"add_slice","method":"post","path":"/tasks","id":"createTask","req":["title:string"],"res_model":"Task","status":201,"idempotent":true,"policy":"authenticated"}]' >/dev/null
  rain routes > before.json
  rain context --snapshot >/dev/null
)

echo "==> All 5 eval workspaces ready under $ROOT"

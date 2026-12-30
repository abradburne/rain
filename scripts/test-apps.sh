#!/usr/bin/env bash
# Generate a fresh CRUD app and a fresh web app, then run their own checks.
# Rain embeds the web, jobs, storage, content and debug runtimes as text, so
# `blood test` in this repository never compiles them. This script does.
#
# Usage: scripts/test-apps.sh [crud] [web]
# Apps are created in a temporary directory, kept only after a failure.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
apps=("$@")
if [ ${#apps[@]} -eq 0 ]; then apps=(crud web); fi
for app in "${apps[@]}"; do
    case "$app" in crud|web) ;; *) echo "usage: scripts/test-apps.sh [crud] [web]" >&2; exit 2 ;; esac
done

# A developer's RAIN_DATABASE_URL or RAIN_DB must never reach these migrations.
for name in $(compgen -e RAIN_ || true); do unset "$name"; done

work=$(mktemp -d "${TMPDIR:-/tmp}/rain-apps.XXXXXX")
rain="$work/rain"

step() {
    echo "==> ${*/#$rain/rain}"
    "$@"
}

# The full report is one long line, so show the brief one after a failure.
app_tests() {
    echo "==> rain test --json"
    "$rain" test --json > "$work/$1.json" || { "$rain" test --brief; return 1; }
}

# Compare a generated file with the source the CLI reports for it.
same() {
    echo "==> rain $2 --source matches $1"
    "$rain" "$2" --source | cmp - "$1"
}

# The second run must have nothing left to apply.
migrate_twice() {
    step "$rain" migrate
    echo "==> rain migrate (again)"
    local before after
    before=$("$rain" status)
    "$rain" migrate
    after=$("$rain" status)
    [ "$before" = "$after" ] || { echo "a second migration changed the status" >&2; return 1; }
}

crud() {
    cd "$work"
    step "$rain" new demo
    cd demo
    step "$rain" generate model User name:string
    step "$rain" generate model Project name:string creator_id:User
    step "$rain" generate model Assignment project_id:Project user_id:User
    step "$rain" generate unique Assignment project_id user_id
    step "$rain" generate add Project sent_at:integer
    app_tests crud
    step "$rain" runtime --check
    same gen/rain_generated.blood models
    same gen/rain_jobs.blood jobs
    migrate_twice
    rm -rf gen
    step "$rain" upgrade
    same gen/rain_generated.blood models
    same gen/rain_jobs.blood jobs
    migrate_twice
    step blood --slot crud check
    step blood --slot crud lint main.blood gen/rain_generated.blood
}

web() {
    cd "$work"
    step "$rain" new portal --postgres --s3 --images
    cd portal
    step "$rain" web
    step "$rain" generate model Note body:string
    # Exercise opt-in filesystem access through the authenticated dispatcher.
    sed '/^priv fn web_action(/s/needs { Authorized,/needs { Authorized, std.sys.Fs,/' web_app.blood > web_app.tmp
    mv web_app.tmp web_app.blood
    grep -q '^priv fn web_action(.*Authorized, std.sys.Fs,' web_app.blood
    sed '/needs { http.App/s/needs { http.App/needs { std.sys.Fs, http.App/' debug.blood > debug.tmp
    mv debug.tmp debug.blood
    # Route installation catches duplicate IDs that source-level checks miss.
    sed '1s/^{/{"x-rain-pages":["\/shelf","\/albums\/{id}"],/' web.json > web.tmp
    mv web.tmp web.json
    grep -q 'x-rain-pages' web.json
    step "$rain" views
    step "$rain" client
    app_tests web
    # An empty or filtered run must not pass for a tested login.
    step "$rain" test --brief -k "login accepts only the exact password"
    step "$rain" runtime --check
    same main.blood entrypoint
    same gen/rain_generated.blood models
    same gen/rain_web.blood web
    same gen/rain_jobs.blood jobs
    same gen/rain_storage.blood storage
    same gen/rain_content.blood content
    same gen/rain_debug.blood debug
    step "$rain" views --check
    [ -f gen/rain_views.blood ] && [ -f gen/rain_contract.blood ]
    step "$rain" client --check
    migrate_twice
    rm -rf gen
    step "$rain" upgrade
    step "$rain" runtime --check
    step "$rain" views --check
    step "$rain" client --check
    migrate_twice
    step blood --slot web check
    step blood --slot web lint main.blood gen/rain_generated.blood
}

step blood -V
(cd "$root" && step blood build -o "$rain")

pids=()
for app in "${apps[@]}"; do
    # A separate shell keeps `set -e` active inside the function.
    ( set -e; "$app" ) > "$work/$app.log" 2>&1 &
    pids+=($!)
done

failed=0
for i in "${!apps[@]}"; do
    if wait "${pids[$i]}"; then
        echo "ok: ${apps[$i]}"
    else
        failed=1
        echo "FAILED: ${apps[$i]} at $(grep '^==> ' "$work/${apps[$i]}.log" | tail -1)" >&2
        tail -n 40 "$work/${apps[$i]}.log" | cut -c1-2000 >&2
    fi
done

if [ "$failed" -ne 0 ]; then
    echo "Apps and full logs kept in $work" >&2
    exit 1
fi
rm -rf "$work"

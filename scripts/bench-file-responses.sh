#!/usr/bin/env bash
# Measure bounded private file responses in a fresh Rain web app.
# Exercises a 64 MiB private file with Rain access policy, byte-range requests,
# 413 ceiling enforcement, 16 concurrent readers, and mid-stream disconnects.
# Tracks peak physical memory (RSS), open file descriptors, p50/p95/max latency,
# and bytes delivered before/after client disconnect.
#
# Usage: scripts/bench-file-responses.sh
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
for name in $(compgen -e RAIN_ || true); do unset "$name"; done

work=$(mktemp -d "${TMPDIR:-/tmp}/rain-file-bench.XXXXXX")
SRV_PID=""
MON_PID=""
cleanup() {
    [ -n "$MON_PID" ] && { kill "$MON_PID" 2>/dev/null || true; wait "$MON_PID" 2>/dev/null || true; }
    [ -n "$SRV_PID" ] && { kill "$SRV_PID" 2>/dev/null || true; wait "$SRV_PID" 2>/dev/null || true; }
    rm -rf "$work"
}
trap cleanup EXIT

rain="$work/rain"
echo "==> Building Rain CLI"
(cd "$root" && blood build -o "$rain") > /dev/null

cd "$work"
echo "==> Scaffolding fresh web app"
"$rain" new filesbench > /dev/null
cd filesbench
"$rain" web > /dev/null

# Add an authenticated private file route (GET /files/{id}) to web.json.
node -e '
const fs = require("fs");
const spec = JSON.parse(fs.readFileSync("web.json", "utf8"));
spec.paths["/files/{id}"] = {
  parameters: [{ name: "id", in: "path", required: true, schema: { type: "integer", minimum: 1 } }],
  get: {
    operationId: "downloadPrivateFile",
    "x-rain-route": true,
    responses: {
      "200": { description: "Private file" },
      "206": { description: "Partial private file" },
      "401": { description: "Unauthenticated" },
      "403": { description: "Forbidden" },
      "404": { description: "Missing" },
      "413": { description: "Selection exceeds buffer limit" }
    }
  }
};
fs.writeFileSync("web.json", JSON.stringify(spec, null, 2) + "\n");
'

# Wire Rain access policy (owner account id == 1 only) + Blood http.serve_file.
CAP_MIB="${1:-2}"
CAP_BYTES=$((CAP_MIB * 1024 * 1024))
node -e '
const fs = require("fs");
const capBytes = process.argv[1];
let src = fs.readFileSync("web_app.blood", "utf8");
src = src.replace(
  "    if slice_allowed(user, req)? is .Some(ok) { return ok }\n    false",
  `    if slice_allowed(user, req)? is .Some(ok) { return ok }
    match typed_route(req) {
        .Some(.Op_downloadPrivateFile(_)) => user.id == 1,
        _ => false,
    }`
);
src = src.replace(
  "needs { Authorized, Cookies,",
  "needs { Authorized, std.sys.Fs, Cookies,"
);
src = src.replace(
  "    // Match typed_route(req) to handle routes declared with x-rain-route in web.json.\n    forbidden()",
  `    match typed_route(req) {
        .Some(.Op_downloadPrivateFile(id)) => {
            if id != 1 { return missing() }
            http.serve_file(
                std.path.OsPath.from_str("private_files"),
                "large.bin",
                req,
                http.FileOptions {
                    index: .None,
                    cache_control: .Some("private, no-store"),
                    max_buffered_bytes: ${capBytes}u64,
                },
            )
        },
        _ => forbidden(),
    }`
);
fs.writeFileSync("web_app.blood", src);
' "$CAP_BYTES"

# Thread std.sys.Fs into debug.blood fixture wrapper.
sed 's/needs { http.App/needs { std.sys.Fs, http.App/' debug.blood > debug.tmp
mv debug.tmp debug.blood

"$rain" views > /dev/null
"$rain" client > /dev/null
echo "==> Building release app binary"
"$rain" build > /dev/null
./rain-app migrate > /dev/null

# Create a deterministic 64 MiB private file on disk.
mkdir -p private_files
echo "==> Generating 64 MiB private fixture"
node -e '
const fs = require("fs");
const chunk = Buffer.alloc(1024 * 1024);
for (let i = 0; i < chunk.length; i++) chunk[i] = (i * 31 + 7) & 0xff;
const fd = fs.openSync("private_files/large.bin", "w");
for (let m = 0; m < 64; m++) {
  chunk[0] = m & 0xff;
  fs.writeSync(fd, chunk, 0, chunk.length, m * 1024 * 1024);
}
fs.closeSync(fd);
'

PORT=3217
RAIN_PORT="$PORT" ./rain-app serve > serve.log 2>&1 &
SRV_PID=$!
for _ in $(seq 1 40); do
    curl -sf "http://127.0.0.1:$PORT/" > /dev/null && break
    sleep 0.1
done

sample_rss_kb() {
    ps -o rss= -p "$SRV_PID" 2>/dev/null | tr -d ' ' || echo 0
}
sample_fds() {
    lsof -p "$SRV_PID" 2>/dev/null | awk 'NR>1' | wc -l | tr -d ' ' || echo 0
}

IDLE_RSS_KB=$(sample_rss_kb)
IDLE_FDS=$(sample_fds)

# Register owner (id=1) and outsider (id=2).
register_user() {
    local name="$1" jar="$2"
    curl -sf -c "$jar" "http://127.0.0.1:$PORT/auth/csrf" > "$jar.csrf"
    local token
    token=$(node -e "console.log(JSON.parse(require('fs').readFileSync('$jar.csrf','utf8')).token)")
    curl -sf -b "$jar" -c "$jar" \
        -H "Origin: http://127.0.0.1:$PORT" \
        -H "X-CSRF-Token: $token" \
        -H "Content-Type: application/json" \
        -d "{\"name\":\"$name\",\"password\":\"BenchmarkPass123!\"}" \
        "http://127.0.0.1:$PORT/auth/register" > /dev/null
}

register_user "Owner" owner.cookies
register_user "Outsider" outsider.cookies
OWNER_COOKIE=$(awk '$6=="rain_session"{print $6"="$7}' owner.cookies)
OUTSIDER_COOKIE=$(awk '$6=="rain_session"{print $6"="$7}' outsider.cookies)

echo "==> Checking access policy and 413 ceiling"
ANON_CODE=$(curl -s -o /dev/null -w "%{http_code}" -H "Range: bytes=0-65535" "http://127.0.0.1:$PORT/files/1")
OUTSIDER_CODE=$(curl -s -o /dev/null -w "%{http_code}" -H "Cookie: $OUTSIDER_COOKIE" -H "Range: bytes=0-65535" "http://127.0.0.1:$PORT/files/1")
FULL_CODE=$(curl -s -o /dev/null -w "%{http_code}" -H "Cookie: $OWNER_COOKIE" "http://127.0.0.1:$PORT/files/1")
OVERSIZE_END=$(((CAP_MIB + 2) * 1024 * 1024 - 1))
OVERSIZE_RANGE_CODE=$(curl -s -o /dev/null -w "%{http_code}" -H "Cookie: $OWNER_COOKIE" -H "Range: bytes=0-$OVERSIZE_END" "http://127.0.0.1:$PORT/files/1")
[ "$ANON_CODE" = "401" ] || { echo "Expected 401 for anonymous, got $ANON_CODE" >&2; exit 1; }
[ "$OUTSIDER_CODE" = "403" ] || { echo "Expected 403 for outsider, got $OUTSIDER_CODE" >&2; exit 1; }
[ "$FULL_CODE" = "413" ] || { echo "Expected 413 for un-ranged 64 MiB file, got $FULL_CODE" >&2; exit 1; }
[ "$OVERSIZE_RANGE_CODE" = "413" ] || { echo "Expected 413 for oversize range above ${CAP_MIB} MiB cap, got $OVERSIZE_RANGE_CODE" >&2; exit 1; }

POST_AUTH_RSS_KB=$(sample_rss_kb)
POST_AUTH_FDS=$(sample_fds)

# Start fast background RSS/FD sampler during load + disconnects.
: > samples.log
: > fd_samples.log
(
    while kill -0 "$SRV_PID" 2>/dev/null; do
        ps -o rss= -p "$SRV_PID" 2>/dev/null | tr -d ' ' >> samples.log || true
        sleep 0.01
    done
) &
MON_PID=$!
(
    while kill -0 "$SRV_PID" 2>/dev/null; do
        lsof -p "$SRV_PID" 2>/dev/null | awk 'NR>1' | wc -l | tr -d ' ' >> fd_samples.log || true
        sleep 0.05
    done
) &
FD_MON_PID=$!

echo "==> Running 16 concurrent readers (64 x 1 MiB authenticated ranges) + 16 mid-stream disconnects"
BENCH_JSON=$(node -e '
const http = require("http");
const net = require("net");
const fs = require("fs");

const PORT = Number(process.argv[1]);
const COOKIE = process.argv[2];
const CAP_MIB = Number(process.argv[3]);
const FILE_BYTES = 64 * 1024 * 1024;
const RANGE_BYTES = 1024 * 1024; // 1 MiB per range
const DISCONNECT_BYTES = Math.min(CAP_MIB, 8) * 1024 * 1024;
const TOTAL_REQS = 64;
const CONCURRENCY = 16;

function fetchRange(idx) {
  const mb = idx % 64;
  const start = mb * RANGE_BYTES;
  const end = start + RANGE_BYTES - 1;
  return new Promise((resolve, reject) => {
    const t0 = process.hrtime.bigint();
    const req = http.request({
      host: "127.0.0.1",
      port: PORT,
      path: "/files/1",
      method: "GET",
      headers: {
        Cookie: COOKIE,
        Range: `bytes=${start}-${end}`,
        Connection: "close"
      }
    }, (res) => {
      if (res.statusCode !== 206) {
        return reject(new Error(`Expected 206, got ${res.statusCode}`));
      }
      if (res.headers["cache-control"] !== "private, no-store") {
        return reject(new Error(`Unexpected cache-control: ${res.headers["cache-control"]}`));
      }
      let len = 0;
      let firstByte = null;
      res.on("data", (chunk) => {
        if (firstByte === null && chunk.length > 0) firstByte = chunk[0];
        len += chunk.length;
      });
      res.on("end", () => {
        const ms = Number(process.hrtime.bigint() - t0) / 1e6;
        if (len !== RANGE_BYTES) return reject(new Error(`Expected ${RANGE_BYTES} bytes, got ${len}`));
        if (firstByte !== (mb & 0xff)) return reject(new Error(`Byte mismatch at MiB ${mb}: got ${firstByte}`));
        resolve(ms);
      });
    });
    req.on("error", reject);
    req.end();
  });
}

function disconnectMidStream() {
  // Request a large range up to min(CAP_MIB, 8) MiB, destroy socket after reading ~32 KiB.
  const reqBytes = DISCONNECT_BYTES;
  return new Promise((resolve, reject) => {
    const sock = net.connect(PORT, "127.0.0.1", () => {
      sock.write(
        `GET /files/1 HTTP/1.1\r\n` +
        `Host: 127.0.0.1:${PORT}\r\n` +
        `Cookie: ${COOKIE}\r\n` +
        `Range: bytes=0-${reqBytes - 1}\r\n` +
        `Connection: close\r\n\r\n`
      );
    });
    let received = 0;
    let destroyed = false;
    sock.on("data", (chunk) => {
      received += chunk.length;
      if (!destroyed && received >= 32768) {
        destroyed = true;
        const beforeDestroy = received;
        sock.destroy();
        resolve({ requested_bytes: reqBytes, received_before_destroy: beforeDestroy, unsent_bytes: Math.max(0, reqBytes - beforeDestroy) });
      }
    });
    sock.on("error", (err) => {
      if (destroyed) return;
      reject(err);
    });
    sock.on("end", () => {
      if (!destroyed) resolve({ requested_bytes: reqBytes, received_before_destroy: received, unsent_bytes: Math.max(0, reqBytes - received) });
    });
  });
}

(async () => {
  const latencies = [];
  let next = 0;
  async function worker() {
    while (next < TOTAL_REQS) {
      const idx = next++;
      latencies.push(await fetchRange(idx));
    }
  }
  await Promise.all(Array.from({ length: CONCURRENCY }, () => worker()));
  latencies.sort((a, b) => a - b);
  const pct = (p) => latencies[Math.min(latencies.length - 1, Math.floor((p / 100) * latencies.length))];

  const disconnects = [];
  for (let i = 0; i < 16; i++) {
    disconnects.push(await disconnectMidStream());
  }
  // Verify server stays healthy immediately after 16 abrupt disconnects.
  const postDisconnectMs = await fetchRange(7);

  const avgReceivedBeforeDestroy = Math.round(disconnects.reduce((s, d) => s + d.received_before_destroy, 0) / disconnects.length);
  const maxReceivedBeforeDestroy = Math.max(...disconnects.map((d) => d.received_before_destroy));
  console.log(JSON.stringify({
    file_mib: FILE_BYTES / (1024 * 1024),
    cap_mib: CAP_MIB,
    concurrent_readers: CONCURRENCY,
    range_requests: TOTAL_REQS,
    range_bytes: RANGE_BYTES,
    p50_ms: Number(pct(50).toFixed(2)),
    p95_ms: Number(pct(95).toFixed(2)),
    max_ms: Number(latencies[latencies.length - 1].toFixed(2)),
    disconnect_trials: disconnects.length,
    disconnect_range_bytes: DISCONNECT_BYTES,
    avg_received_before_destroy_bytes: avgReceivedBeforeDestroy,
    max_received_before_destroy_bytes: maxReceivedBeforeDestroy,
    post_disconnect_probe_ms: Number(postDisconnectMs.toFixed(2))
  }));
})().catch((e) => { console.error(e); process.exit(1); });
' "$PORT" "$OWNER_COOKIE" "$CAP_MIB")

kill "$MON_PID" "$FD_MON_PID" 2>/dev/null || true
wait "$MON_PID" "$FD_MON_PID" 2>/dev/null || true
MON_PID=""
sleep 1.5
SETTLED_RSS_KB=$(sample_rss_kb)
SETTLED_FDS=$(sample_fds)
echo "$SETTLED_RSS_KB" >> samples.log
echo "$SETTLED_FDS" >> fd_samples.log

PEAK_RSS_KB=$(awk 'BEGIN{m=0} {if($1+0>m) m=$1+0} END{print m}' samples.log)
PEAK_FDS=$(awk 'BEGIN{m=0} {if($1+0>m) m=$1+0} END{print m}' fd_samples.log)

node -e '
const bench = JSON.parse(process.argv[1]);
const kbToMiB = (kb) => Number((Number(kb) / 1024).toFixed(2));
const report = {
  ...bench,
  policy_checks: {
    anonymous_status: Number(process.argv[2]),
    outsider_status: Number(process.argv[3]),
    full_64mib_status: Number(process.argv[4]),
    oversize_range_status: Number(process.argv[5])
  },
  rss_mib: {
    idle: kbToMiB(process.argv[6]),
    post_auth: kbToMiB(process.argv[7]),
    peak: kbToMiB(process.argv[8]),
    settled: kbToMiB(process.argv[9])
  },
  open_fds: {
    idle: Number(process.argv[10]),
    post_auth: Number(process.argv[11]),
    peak: Number(process.argv[12]),
    settled: Number(process.argv[13])
  }
};
console.log(JSON.stringify(report, null, 2));
' "$BENCH_JSON" \
  "$ANON_CODE" "$OUTSIDER_CODE" "$FULL_CODE" "$OVERSIZE_RANGE_CODE" \
  "$IDLE_RSS_KB" "$POST_AUTH_RSS_KB" "$PEAK_RSS_KB" "$SETTLED_RSS_KB" \
  "$IDLE_FDS" "$POST_AUTH_FDS" "$PEAK_FDS" "$SETTLED_FDS"

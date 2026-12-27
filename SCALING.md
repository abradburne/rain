# Scaling Rain

Use one SQLite listener and a separate jobs worker for a small app. Start with the [bounded Caddy example](OPERATIONS.md#burst-handling-and-cpu-use). Measure request latency, in-flight requests, 503s, CPU, database waits, and oldest queued job separately.

| Symptom | First experiment | Check |
| --- | --- | --- |
| Short bursts, idle between peaks | Queue at the proxy | Tail latency and retry count |
| CPU-intensive calculation | Batch independent inputs on worker threads | CPU time and throughput against serial |
| One synchronous handler blocks other requests | Move long work to a job or isolate its listener | p99 on unrelated routes |
| Writers contend on one SQLite file | Shorten transactions, then test PostgreSQL | Lock waits and commit latency |
| Busy web loop with database headroom | Add one web process | Successful requests/sec and p95 at equal load |
| Need machine failover | Replicate the web tier behind a load balancer | Stop a node during keyed writes and reconnect live clients |

## Threads inside one process

Each HTTP process has one reactor. It can wait on many sockets, but synchronous request handlers share that loop. Increasing `RAIN_HTTP_LIMIT` adds connection slots. For parallel HTTP handlers run multiple processes. The generated server has no per-request thread pool.

For independent CPU work, use Blood's native pool inside a dedicated compute program. The following helper is exercised in `scaling_tests.blood`.

```blood
priv fn batch_digests(chunks: Vec<str>) -> Vec<str> needs { std.tasks.Tasks } {
    std.tasks.par_map(chunks.view_of(), |chunk: str| -> str {
        std.enc.hex_32(std.crypto.sha256(chunk))
    })
}
```

Call `provide { std.tasks.PoolTasks } { batch_digests(chunks) }` from the worker's main function. Bound batch size and total bytes. Pass owned data, keep the database and request services on their owning thread, and persist the ordered results after joining. A local release run on 64 chunks of 256 KiB gave median times of 6.54 ms serial and 0.96 ms with pool width 14 over five runs. Small tasks may cost more to schedule than they save.

Rain's ordinary `perform_job` runs inside a write transaction. Keep it short. For long work use a separate compute stage with a durable claim, renewable lease, stable effect key and a short guarded completion transaction. The image pipeline is an example. Avoid running a full-width pool in every replica.

## Multiple cores on one host

PostgreSQL support is experimental. Read the [database and TLS cautions](OPERATIONS.md) before using it. Select `--postgres` along with all existing feature flags in a clean app. Migrate data separately. Run `rain deploy` and review the following generated examples.

- `rain-web@.service` uses the instance number as the loopback port. Start with `rain-web@3001` and `rain-web@3002`. Omit RAIN_PORT and RAIN_DB from the common environment file. Inject RAIN_DATABASE_URL and set the same HTTPS RAIN_ORIGIN everywhere.
- `Caddyfile.replicas` balances HTTP and WebSocket upgrades across both listeners and checks readiness. Replace every occurrence of chat.example.org including health headers. Check both upstreams directly with the public Host header. The transfer example is separate. Merge its transfer matcher before the ordinary proxy if required.
- `rain-worker@.service` runs an independent all-queue consumer. Start with one instance, then add another only if queue age grows and the database has capacity. Use these instances in place of the single-service examples. Never run migrations from each replica.

Count all processes, including rolling replacements and workers, when sizing database pools. Reserve capacity for administration. Size queue and live limits per upstream. Enforce aggregate authentication and connection limits at the edge since local rate limits and peer caps are per process.

## Containers and multiple machines

```text
TCP load balancer on 443
  ├── node A or pod A   Caddy TLS → loopback Rain
  └── node B or pod B   Caddy TLS → loopback Rain
                    shared PostgreSQL ← independent jobs workers
                    shared object store when enabled
```

1. Package the same release binary, views and assets everywhere. Run one migration task against the shared database. For incompatible changes drain all old readers and writers first.
2. Rain binds loopback. In a pod, share a network namespace with the TLS proxy. On separate machines run the proxy locally on each. Route TCP to each proxy and provision the public certificate on every node. Keep database traffic private and use verified TLS. A separate container on an ordinary bridge cannot reach another container's loopback.
3. Use the same public origin, registration policy, session mode, cookie keys when applicable and storage settings. Use database sessions or consistent cookie keys. Keep work receipts, invalidations and jobs shared. Avoid per-node SQLite files or a network-mounted SQLite database.
4. Admit a node only after `rain-app ready` and `/_rain/ready` with the correct Host succeed. Preserve upgrades. A live socket stays on its listener until disconnect. Other listeners poll committed changes. Test reconnect and refresh after a node disappears.
5. Drain old targets at the load balancer before termination. Allow in-flight work to finish and reconnect long-lived clients. Roll back to a compatible binary if error rate or queue age grows. Load balancer, database and object-store availability each need a separate failover plan.

Proxy queues are volatile. Acknowledge asynchronous work only after a durable enqueue. Retry a lost keyed response using the same handle and payload. Reconcile an ambiguous unkeyed result before resubmitting. Verify with Board's isolated `tests/replicas.mjs` first, then repeat through the real edge and exercise worker loss, network interruption and database failover.

## Rehearse failure under traffic

In the sibling board-rain checkout, follow LOAD.md. Run `node tests/replicas.mjs ./rain-app --soak sqlite 120` or select `--soak postgres 120` with a PostgreSQL-enabled build. Inspect tail latency, retries, first write after listener loss, restart time and sampled web RSS. Require restored counts and elapsed leases. Run real ingress and database failover drills separately on isolated hosts.

### Two hosts and database failover

Use the Board driver documented in board-rain/LOAD.md with two approved SSH forwards into a disposable deployment. Keep the ports distinct, match the remote loopback ports and use the same release and isolated PostgreSQL primary. Compare per-node p99, application RSS, database waits and load-generator utilization. Record host identity separately. Two ports alone cannot prove machine isolation.

For a local promotion rehearsal use `node tests/replicas.mjs ./rain-app --failover postgres` in a PostgreSQL-enabled Board copy. The driver creates its own primary and synchronous standby, stops the primary while requests are active, promotes the standby, then relaunches both listeners and replays keyed writes. It can stop only the clusters it created. This measures explicit recovery with a local controller.

For a real incident, rely on the database operator to fence the old writer and select one writable primary. Drain unready targets. Confirm the promoted database contains the required commits, then update the writer endpoint for web, workers and migration tasks. Recycle stale connections and check readiness, authenticated reads, a keyed write and worker coverage before restoring traffic. Reconcile unknown outcomes against durable receipts. Async replication can lose receipts along with data. Never replay external effects solely on the basis of an absent receipt. Rebuild standby coverage before the next drill.

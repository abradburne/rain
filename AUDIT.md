# Rain 0.0.5 verification notes

Rain remains in preview. These checks cover local single-process and multi-process deployments. Use test credentials and disposable data. See [operations](OPERATIONS.md) before upgrading.

## Repeatable checks

1. Run `blood test`, `blood check` and `blood lint` in Rain, then `scripts/test-apps.sh` to test the embedded runtimes in fresh apps. Build the CLI and generate a fresh web project. Run `rain runtime --check`. Compare the generated entrypoint and runtime with the project under review. Preserve application-specific changes.
2. In [Ember](https://github.com/abradburne/ember-rain), run `rain views --check`, `rain client --check`, `rain deploy --check` and `rain test --json`. Check the exit status of each command. Run `rain release` to produce the local binary and manifest.
3. On a copy of a database from before the runtime ledger, expect `runtime.pending` even when model pending is zero. Check that readiness fails. Force the application backfill to fail on a disposable copy and confirm that the ledger stays pending. Remove the injected failure, migrate twice and check readiness. A second run must leave the same version and data.
4. Exercise both session stores with SQLite and PostgreSQL. Test single-use invitation redemption, suspension with an open socket, resume, session revocation, idle expiry and restore reset. Confirm that an old cookie cannot regain access. In production mode omit the registration setting and confirm startup fails.
5. Stop a required worker while the queue is empty. With RAIN_QUEUES configured, check doctor after the heartbeat expires. Separately check scheduler freshness. Restore workers and confirm recovery.
6. Use a retained request ID to inspect SQL counts and related jobs. Export a regression with `rain replay ID --test example_tests.blood` and run it with `blood test example_tests.blood`. Retry export to the same name and check that the file is unchanged.

## Local measurements

| Scenario | Before | After |
| --- | ---: | ---: |
| 120 rooms, 6,040 memberships, 1,200 pending entries | 161 SQL statements | 4 SQL statements |
| Same directory read, median | 1.94 ms | 1.44 ms |
| Same directory read, p95 | 2.10 ms | 1.51 ms |
| Fresh 32 MiB upload in 64 chunks | 132 client calls | 67 client calls |

The directory comparison used a release build, in-memory SQLite, 60 alternating runs and identical JSON. The upload counts came from a stubbed client. A separate three-part browser upload exercised token reuse. These numbers do not predict network throughput or production latency.

## Concurrency and recovery checks

Board now exercises listener loss under sustained reads and keyed writes, worker expiry, missing scheduler ticks, restart and backup restoration. See the sibling board-rain LOAD.md for commands and limits. PostgreSQL kills a claimant after commit of its lease. SQLite seeds the abandoned lease.

- Four worker processes handled 2,400 jobs per database on SQLite and PostgreSQL. All 4,800 attempts appeared in the journal. This test covers database work. Receivers of external effects still need idempotency.
- With both session stores on both databases, two web processes delivered updates, coalesced changes and enforced revocation across processes. Check reconnect behavior after restarting a process.
- Eight slow uploads occupied the two transfer processes behind Caddy. The next transfer received 503 while a chat write returned 201. With an 800 ms delay on a local S3 fixture, a shared listener blocked a chat read for 801 ms. Isolated chat reads had a p95 of 2.09 ms over 40 requests with tracing on while an upload and image job ran.
- Suspending an account during an object read and revoking sessions during a staged write each returned 403. After restoring SQLite and the fixture objects, session reset, membership checks and byte comparison passed. Deliberate damage failed storage verification.
- See [Ember's dynamic HTTP benchmark](https://github.com/abradburne/ember-rain/blob/main/BENCHMARKS.md) for the workload and commands.

## Before a private pilot

- Arrange independent review of authentication, account recovery and transport. Rehearse recovery with the actual storage provider.
- Measure sustained multi-host load, memory under slow readers and queue delays. Downloads still buffer data. Exercise network partitions and duplicate external effects.
- Add a contract test for every published operation. Check data loading separately for HTML navigation and typed clients.

## Board fault rehearsals

Use board-rain/LOAD.md for slow HTTP readers, idle headers, two-node replay checks and PostgreSQL promotion during writes. The local promotion test uses a stopped primary and a synchronous standby. The local driver cannot establish cross-machine latency, survival of a live network partition or safety of asynchronous failover. Keep separate evidence for those cases.

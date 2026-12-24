# Rain 0.0.1 verification notes

Rain remains in preview. These checks cover a local development setup with a single web process. Use test credentials and disposable data. See [operations](OPERATIONS.md) before upgrading.

## Repeatable checks

1. Run `blood test`, `blood check` and `blood lint` in Rain. Build the CLI and generate a fresh web project. Compare the generated entrypoint and runtime with the project under review. Preserve application-specific changes.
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

## Before a private pilot

- Arrange independent review of authentication, account recovery and transport. Exercise restored files and permissions with real object-store backups.
- Measure chat latency and memory while a slow upload and image jobs overlap. Establish limits for queues, concurrent transfers and slow peers.
- Exercise competing workers, expired leases and duplicate external effects on both databases. Keep one web process until updates and revocations propagate across processes.
- Add a contract test for every published operation. Check data loading separately for HTML navigation and typed clients.

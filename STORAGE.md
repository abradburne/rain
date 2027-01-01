# File storage

In a Rain web app, run `rain migrate` and `rain storage check`. No extra service is required. The default database adapter stores original bytes with the attachment transaction. This works with SQLite and PostgreSQL. Use `rain content` for machine-readable limits and `rain storage` for counts.

## Private S3 bucket

Set these values in the application environment. Replace the example bucket and match the region to your endpoint.

```sh
export RAIN_STORAGE=s3
export RAIN_S3_ENDPOINT=https://s3.us-east-1.amazonaws.com
export RAIN_S3_REGION=us-east-1
export RAIN_S3_BUCKET=example-private-bucket
```

Inject RAIN_S3_ACCESS_KEY and RAIN_S3_SECRET_KEY through your secret manager. The built-in adapter uses static credentials, path-style requests and SigV4. It has no session token support. Use a lowercase HTTPS origin without a path or trailing slash. Development also accepts http://127.0.0.1 with an explicit port. The endpoint must be reachable from both the browser and the server. Production rejects private network addresses.

Keep the bucket private and use a separate bucket per environment. Grant GetObject, PutObject and DeleteObject only under rain/incoming/, rain/files/ and rain/check/. Configure browser CORS on the bucket for the exact application origin. For example, on S3 use this rule with your real origin.

```json
[{"AllowedOrigins":["https://chat.example.com"],"AllowedMethods":["PUT"],"AllowedHeaders":["Content-Type"]}]
```

Run `rain storage check` to write, read, verify and delete a probe object. Also test from a browser to exercise CORS. Keep clocks synchronized and redact query strings, upload URLs and tokens from logs. Outbound TLS and SigV4 signing use Blood's statically linked AWS-LC backends (`tls.awslc` and `crypto.awslc`); Blood and Rain remain pre-alpha.

## Application contract

Keep the application policy in charge of parent record access. Include Storage, sql.Db, std.sys.Random and std.sys.Clock in the upload handler's effects. Give each record type a stable space. Accept one file per record. The single-request and direct PUT paths allow 1 byte through 2 MiB. The multipart path allows up to 32 MiB.

1. Authenticate and authorize the destination. Pass the session account, authorized scope ID and UploadRequest to `begin_upload(space,account,scope,input)`. Input fields are filename, byte_size and lowercase hex SHA-256 checksum. Protect both application POSTs with CSRF.
2. If the grant URL is empty, send the file to the raw endpoint described in the [attachment example](README.md#attach-a-file). Call `prepare_file` before opening the transaction.
3. Otherwise PUT the exact file bytes to the signed URL with application/octet-stream and no app credentials. The grant signs the length and expires after five minutes. Submit only the token to the app. Reauthorize and call `verify_upload(space,account,scope,token)` outside the transaction. Reject a missing result. Rain fetches and hashes the staged bytes, then writes a separate private object. This costs a server read and write. Reusing the staging URL cannot overwrite the published copy.
4. In either path, start a write transaction, recheck permission, create the record and call `attach(space,id,file)` with the resulting PendingFile. This consumes any direct grant atomically with the record. Roll back the entire transaction on error.

Use `Rain.upload(file,{begin,complete,relay})` in Rain views or import `uploadFile` from the generated TypeScript client. Pass same-origin endpoint paths to the view helper. Pass callbacks bound to the destination to the TypeScript helper. The helpers use Web Crypto on secure origins or localhost. Neither helper defines application routes.

## Resumable uploads

Use `Rain.multipart(file,{resume,part,complete,progress,signal})` in a view, or import `multipart` from the generated TypeScript client. The view takes same-origin paths. The client takes callbacks. Progress receives confirmed bytes and total bytes. An AbortSignal can interrupt the upload. Reselecting the same file and running the helper again resumes it, including after a reload. No upload credentials are stored in browser storage.

Rain streams the file at the application level in sequential 512 KiB requests. Both helpers make a first pass over slices to calculate the part hashes, then send only missing slices. Memory during upload is bounded by part size. The maximum file size is 32 MiB. Downloads and image workers still buffer the original. Do not raise the limit without accounting for worker and response memory.

Define three CSRF-protected operations. Check membership on every request. Derive the account and scope from the session and authorized route.

1. Pass a MultipartRequest to `resume_upload(space,account,scope,input)`. It contains filename, byte_size and hashes, the concatenated lowercase SHA-256 hex digests of each part in order. The returned cursor includes a token, a confirmed byte count and a fixed expiry 24 hours after creation. Matching includes all input fields, account, scope, space and storage driver.
2. Mark a POST operation with `x-rain-route` and `x-rain-part` set to true. Declare an application/octet-stream body and required X-Rain-Upload and Upload-Offset headers. Call `upload_part(space,account,scope,req)`. The offset counts bytes from zero. A verified duplicate returns the current cursor. An invalid part or gap returns 409. After a lost acknowledgement, request the cursor again. Never log upload headers.
3. Use the existing verify_upload and attach flow for completion. Only a complete cursor can be consumed. If the parent transaction fails, completion can be retried. After a lost completion response, check the parent record before starting another upload.

The database adapter stores independent chunks. With an external adapter, each verified part goes through the application into a private object. Publication commits an ordered manifest without assembling or copying the file. This protocol works across providers and does not invoke S3's native multipart API. Retain every referenced object when backing up. Schedule `rain storage prune` even on database-only deployments to reclaim expired partial uploads.

## Image jobs

Attaching a PNG, JPEG, GIF or WebP filename queues a deduplicated rain.variants job on the images queue in the parent transaction. Only the space, record ID and checksum go in the job. The worker checks the bytes and generates both sizes outside the application write transaction. Writes check the current checksum, lease and attempt. A detached file is skipped. Invalid image bytes produce an unsupported result. Storage failures use the standard retry policy.

`rain dev` drains jobs in the web loop, so a large decode may temporarily delay local requests. In production use the all-queues worker or supervise `./rain-app jobs worker images` alongside the other queues. Give the worker the same storage configuration as the server.

Check access before every `download` or `image_variant` call. Originals are verified against SHA-256. Request `.Thumbnail` or `.Preview` for a PNG with a maximum long edge of 240 or 800 pixels. A cache miss returns HTTP 202 with Retry-After and queues missing work for older files. The worker never upscales. The TypeScript client raises RainError with status 202 while processing. Rain caches the result in the database by record, checksum and size. PNG, JPEG, WebP and GIF inputs are subject to decoder limits including six million pixels and 8192 pixels per side. Unsupported images return 415. Keep the original download available.

## Custom providers

Bind a Blood layer implementing Storage in the app-owned storage.blood before calling run_app. See FixtureStorage in `rain storage --source` for an isolated test adapter. Use a stable driver name. The database driver returns inline bytes. External drivers must return the supplied opaque key from write. Implement fetch and idempotent remove for external keys. Return an empty URL from upload_url for relay-only storage or a five-minute PUT URL bound to the supplied key and length. Keep generated rain_storage.blood unchanged.

## Retention and recovery

Call `detach` in the record deletion transaction. Run `rain storage prune` regularly. It removes expired tickets and up to 100 due objects for the active driver per invocation. Staging objects have an hour of grace after expiry. Failed final writes have an hour of grace too. Monitor cleanup_due and configure noncurrent version retention separately for versioned buckets.

Existing database originals remain readable after enabling S3. Rain records driver and key, so switching buckets or drivers does not migrate external files. Back up the database and bucket together. Restore both before enabling cleanup.

## Check a restored installation

Keep traffic and workers stopped. Restore the database and matching object versions to isolated paths. Run `rain storage verify` or `./rain-app storage verify` with the restored configuration. It reads the original file metadata in pages of 64 and verifies the checksum and size of each published original. Multipart records are checked one part at a time. Expect a zero exit code, failed equal to zero and counts consistent with the backup. A missing or damaged object causes a nonzero exit and reports the first affected space and record ID. This command cannot detect missing database rows without a separate backup inventory. It excludes cached variants and unfinished uploads. Also test authorized and denied downloads and reset restored sessions before reopening.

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

Run `rain storage check` to write, read, verify and delete a probe object. Also test from a browser to exercise CORS. Keep clocks synchronized and redact query strings, upload URLs and tokens from logs. Blood's TLS implementation is unaudited.

## Application contract

Keep the application policy in charge of parent record access. Include Storage, sql.Db, std.sys.Random and std.sys.Clock in the upload handler's effects. Give each record type a stable space. Accept one file of 1 byte through 2 MiB per record.

1. Authenticate and authorize the destination. Pass the session account, authorized scope ID and UploadRequest to `begin_upload(space,account,scope,input)`. Input fields are filename, byte_size and lowercase hex SHA-256 checksum. Protect both application POSTs with CSRF.
2. If the grant URL is empty, send the file to the raw endpoint described in the [attachment example](README.md#attach-a-file). Call `prepare_file` before opening the transaction.
3. Otherwise PUT the exact file bytes to the signed URL with application/octet-stream and no app credentials. The grant signs the length and expires after five minutes. Submit only the token to the app. Reauthorize and call `verify_upload(space,account,scope,token)` outside the transaction. Reject a missing result. Rain fetches and hashes the staged bytes, then writes a separate private object. This costs a server read and write. Reusing the staging URL cannot overwrite the published copy.
4. In either path, start a write transaction, recheck permission, create the record and call `attach(space,id,file)` with the resulting PendingFile. This consumes any direct grant atomically with the record. Roll back the entire transaction on error.

Use `Rain.upload(file,{begin,complete,relay})` in Rain views or import `uploadFile` from the generated TypeScript client. Pass same-origin endpoint paths to the view helper. Pass callbacks bound to the destination to the TypeScript helper. The helpers use Web Crypto on secure origins or localhost. Neither helper defines application routes.

Check access before every `download` or `image_variant` call. Originals are verified against SHA-256. Request `.Thumbnail` or `.Preview` for a PNG with a maximum long edge of 240 or 800 pixels. The first request decodes and resizes synchronously without upscaling. Rain caches the result in the database by record, checksum and size. PNG, JPEG, WebP and GIF inputs are subject to decoder limits including six million pixels and 8192 pixels per side. Unsupported images return 415. Keep the original download available.

## Custom providers

Bind a Blood layer implementing Storage in the app-owned storage.blood before calling run_app. See FixtureStorage in `rain storage --source` for an isolated test adapter. Use a stable driver name. The database driver returns inline bytes. External drivers must return the supplied opaque key from write. Implement fetch and idempotent remove for external keys. Return an empty URL from upload_url for relay-only storage or a five-minute PUT URL bound to the supplied key and length. Keep generated rain_storage.blood unchanged.

## Retention and recovery

Call `detach` in the record deletion transaction. Run `rain storage prune` regularly. It removes expired tickets and up to 100 due objects for the active driver per invocation. Staging objects have an hour of grace after expiry. Failed final writes have an hour of grace too. Monitor cleanup_due and configure noncurrent version retention separately for versioned buckets.

Existing database originals remain readable after enabling S3. Rain records driver and key, so switching buckets or drivers does not migrate external files. Back up the database and bucket together. Restore both before enabling cleanup.

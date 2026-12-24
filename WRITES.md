# Retry a write after a lost response

A phone loses its connection just after the server commits a message. Sending a fresh POST could create another message. Waiting for a WebSocket update leaves the sender guessing. A keyed write lets the sender repeat the same intent and recover the original result.

Rain supports this on opted-in JSON POSTs and their native forms with SQLite or PostgreSQL and either built-in session provider. The [Ember handler](https://github.com/abradburne/ember-rain/blob/main/web_app.blood) shows a complete example.

## Call from a web client

Run `rain context route create_messages` in Ember. Look for `x-rain-idempotency`, the optional argument and the 409 response. Generate one key per user action and retain it while the result is uncertain.

```ts
import { api, newWriteKey } from './rain_client'

const key = newWriteKey()
const draft = { room_id: 7, body: 'Meet at noon?' }
const send = () => api.create_messages(draft, key)
await send()
```

Call the same `send()` again only if the response is lost and the account, operation and intended fields are unchanged. An intentional second message needs a fresh key, even with identical text. Use HTTPS or localhost for browser randomness. The generated `WriteKey` is an opaque in-memory handle. Keep the original object for retries. Serializing, cloning or rebuilding it loses the handle. In a reactive UI, keep it outside deep reactive proxies. The first send pins the CSRF token, including concurrent calls. Changing sessions in another tab causes the retry to fail CSRF validation instead of posting as a different user. The client stops retries one minute before the 24-hour limit. Clear pending sends on account changes. Never put keys, CSRF values or message text into logs, URLs or agent prompts.

An HTTP client sends one `Idempotency-Key` header with 16–128 ASCII letters, digits, underscores or hyphens. Use a random UUID. Native forms include `write_field()?` as a trusted hidden field named `_idempotency`, alongside the normal CSRF field. Render a new form after success. Neither key format replaces CSRF or authorization.

For an enhanced form, `Rain.submit(form,button)` takes the key and CSRF token from the form, keeps them out of the JSON body and rotates the hidden key after confirmed success. If the API requires numbers or structured values, pass a typed body and optional abort signal. Ember uses this for message submission.

```js
await Rain.submit(form, undefined, {
  body: { room_id: 7, body: 'Meet at noon?' },
  signal: AbortSignal.timeout(15000)
})
```

After a timeout, keep the same form, account and input until delivery is confirmed. If the user deliberately abandons the original intent, render a fresh form or replace the hidden field with a new UUID using `Rain.newWriteKey()`. Only use that raw string for the HTTP header or hidden form field. Use the generated module's opaque `newWriteKey()` with its TypeScript methods.

| Result | What to do |
| --- | --- |
| Successful response with `Idempotency-Replayed: true` | Treat the original write as complete. Its database effects did not run again. |
| 400 | Fix the malformed, duplicate, mixed or unsupported key. |
| 401 or 403 | Stop and recheck the actor, session, CSRF and current policy. |
| 409 | Check the original intent. The input changed, or the original result is no longer available. Never automatically swap in a fresh key. |
| 422 | Correct the input. A rejected draft creates no receipt. |
| Network failure or uncertain server error | Keep the same key while confirming the outcome. Stop before expiry and inspect state. |

Skipping the key keeps ordinary POST semantics. A keyed retry after 24 hours can create a new record. A restore from an older backup can also lose receipts. The client and server never schedule automatic retries of a user's POST.

## Implement the operation

1. Upgrade to [runtime 4](OPERATIONS.md#upgrade-to-runtime-4) and migrate. In web.json add `"x-rain-idempotency": true` to the public JSON POST, declare 400 and 409 responses, and add this parameter alongside the CSRF header.
2. Keep the operation ID stable. Document the replay header on successful responses and the optional form field when accepting native forms.
3. Run `rain views` to regenerate routes and client types. The declaration enables the key on this operation. The handler must implement the transaction below.

```json
{
  "in": "header",
  "name": "Idempotency-Key",
  "required": false,
  "schema": { "type": "string", "pattern": "^[A-Za-z0-9_-]{16,128}$" }
}
```

Validate the request and build canonical input from the effective write fields. Include resource IDs, tenant or workspace IDs where relevant, normalized content and every other value that changes the action. Use an unambiguous encoding. Omit transport details, tokens, timestamps and server-assigned IDs. Ember uses a positive decimal room ID, a slash and the trimmed message text.

Inside `sql.tx_write`, provide `sql.InTx(tx.id())` and call an app helper such as Ember's `post_message`. Lock the resource in a consistent order and recheck authorization before either callback. This excerpt assumes the caller already prepared an authorized draft and checked room membership inside that transaction.

```blood
let canonical = "${room.id}/${draft.body}"
write_once(tx,user,req,canonical,|| -> WriteResult<Message> {
    let .Some(saved) = save_messages(.None,draft)? else { fail sql.Error.Internal }
    queue_message(saved)?
    WriteResult { id:saved.id, value:saved }
},|id: i64| -> Option<Message> {
    let .Some(original) = find_messages(id)? else { return .None }
    if original.creator_id != user.id || original.room_id != room.id || original.body != draft.body { return .None }
    .Some(original)
})?
```

After `sql.tx_write` returns, pass the outcome to `write_response(req,outcome,"/chat/${room.id}","Message sent")`. JSON callers get 201. Native forms with a simple local destination get 303. The optional flash runs once and a failed flash leaves the successful response intact.

For custom responses, map `.Created(value)` to the normal success response. On `.Replayed(value)` return the same status and add `Idempotency-Replayed: true`. Map `.Denied` to 403 and both `.Conflict` and `.Unavailable` to the same 409 without disclosing stored data. Pass failures out of the transaction to roll it back. Keep all effects in the same database transaction, including durable jobs, search changes and notification records. A direct email, third-party API call or object-store write cannot be rolled back by this helper.

## Retention and operations

The primary key is a digest of account, operation ID and key. A separate digest binds the canonical input. The database also stores the account, expiry and positive result ID. It holds no raw key or cached response. A retry reloads the result under current policy. Both built-in session stores use the same revocable access grants. Custom providers must maintain those grants or keyed requests fail closed.

A conditional insert claims the receipt before calling the create callback. On SQLite the transaction starts with a writer reservation. PostgreSQL waits for a conflicting receipt transaction to finish. A failed creation rolls back its claim. Retrying never extends the 24-hour window.

Run `prune_writes(now)?` from a scheduled job with Unix seconds. It removes up to 1,000 expired receipts per transaction. A true result means the batch was full. Enqueue a follow-up job without an active deduplication key, then return so the next batch gets a new transaction. Monitor the maintenance worker. Expiry applies even if cleanup is delayed. Rate-limit new posts and monitor retained rows according to traffic.

Read `write.state` in `rain explain ID` to distinguish a retry from a new write. Check `write_cleanup_lag_seconds` in `rain doctor`. See [retry diagnostics](DEBUGGING.md#check-a-delivery-retry) for safe replay and test export. Add tests for concurrent submissions, changed input, account isolation, loss of access, rollback and expiry. See [Ember's integration checks](https://github.com/abradburne/ember-rain/blob/main/bench/write-retries.mjs).

# Recover a lost POST response

One intent, one random key. Retry with the same account, operation and normalized input. Rain can recover the original result for **24 hours** on SQLite and PostgreSQL. A later retry, a new key or a restored backup missing the receipt can create another record. Unkeyed requests remain ordinary POSTs.

## Send

In [Ember](https://github.com/abradburne/ember-rain), run `rain context route create_messages`. Check for `x-rain-idempotency` and an optional `WriteKey` argument.

```ts
import { api, newWriteKey } from './rain_client'

const key = newWriteKey()
const draft = { room_id: 7, body: 'Lunch?' }
const send = () => api.create_messages(draft, key)
await send()
```

If delivery is uncertain, repeat `send()`. Keep the original opaque handle in memory, outside reactive proxies. A JSON round trip loses it. The first call pins CSRF, so another tab switching sessions blocks the retry. Use HTTPS or localhost. The client stops a minute before expiry. Never log keys, credentials or drafts.

- HTTP clients send one `Idempotency-Key` header containing 16–128 ASCII letters, digits, underscores or hyphens. Use a random UUID.
- Native forms include `write_field()?` alongside the CSRF field. Render a fresh form after success.
- `Rain.submit(form,button)` sends the hidden `_idempotency` and CSRF values as headers and rotates the key after success. For typed fields, pass a third argument such as `{body: draft}`. Keep the form unchanged during an uncertain send.

| Response | Action |
| --- | --- |
| Success with `Idempotency-Replayed: true` | Delivery confirmed. The create callback did not run again. |
| 400 | Fix a malformed, duplicate, mixed or unsupported key. |
| 401 or 403 | Check identity, CSRF and current access. |
| 409 | Review original intent and result visibility. Never rotate keys automatically on conflict. |
| 422 | Correct the draft. Validation precedes the claim. |

## Implement

Upgrade to [runtime 4](OPERATIONS.md#upgrade-to-runtime-4). In web.json set `"x-rain-idempotency": true` on your JSON POST. Declare 400 and 409, the replay header on success and this optional parameter beside CSRF.

```json
{
  "in": "header",
  "name": "Idempotency-Key",
  "required": false,
  "schema": { "type": "string", "pattern": "^[A-Za-z0-9_-]{16,128}$" }
}
```

Run `rain views`. The flag accepts the header. **The handler must implement the transaction.** Keep operation IDs stable. Validate first, then use `sql.tx_write` and `sql.InTx(tx.id())`. Call an app helper that locks the resource and rechecks authorization before invoking `write_once`.

```blood
write_once(tx,user,req,|| -> str { "${room.id}/${draft.body}" },|| -> WriteResult<Message> {
    let .Some(saved) = save_messages(.None,draft)? else { fail sql.Error.Internal }
    queue_message(saved)?
    WriteResult { id:saved.id, value:saved }
},|id: i64| -> Option<Message> {
    let .Some(original) = find_messages(id)? else { return .None }
    if original.creator_id != user.id || original.room_id != room.id || original.body != draft.body { return .None }
    .Some(original)
})?
```

1. The first callback encodes all effective inputs unambiguously, including tenant and resource IDs. Omit tokens and timestamps. Unkeyed calls skip it.
2. The second inserts and queues work. Propagate failures to roll back the receipt and all writes. External calls cannot roll back.
3. The third reloads a positive result ID under current policy. Returning None prevents disclosure.

After commit, `write_response(req,outcome,"/chat/${room.id}","Message sent")` handles 201 JSON, a local 303 form redirect and a one-time best-effort flash. See [Ember's handler](https://github.com/abradburne/ember-rain/blob/main/web_app.blood).

## Operate

Receipts store digests, account and result IDs, and expiry. Both built-in session providers maintain the revocable grants checked inside the transaction. A custom provider must maintain these grants for keyed writes.

Run `prune_writes(now)?` with Unix seconds from a scheduled job. A true result means 1,000 expired rows were removed. Enqueue another batch without an active deduplication key and return to release the transaction. Delayed cleanup never extends expiry. Monitor backlog and storage as traffic grows.

Inspect `write.state` in `rain explain ID` and `write_cleanup_lag_seconds` in `rain doctor`. See [safe diagnostics](DEBUGGING.md#check-a-delivery-retry) and [two-listener tests](https://github.com/abradburne/ember-rain/blob/main/bench/write-retries.mjs).

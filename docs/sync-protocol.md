# Sync Protocol

Manual, delta-based, pull-then-push sync between the local Drift DB and the server's SQLite DB. Triggered **only** by `SyncController.syncNow()` (a "Sync Now" button or explicit backup/restore action).

## Design principles

- **The server orders changes, not the client.** Every write on the server gets a monotonic `serverSeq`. Clients pull by `serverSeq`, never by a client-supplied timestamp, so client clock skew cannot cause missed records.
- **Client `updatedAt` is used only for "latest wins"** comparisons. Clock skew between devices is an accepted limitation; the server rejects timestamps more than 5 minutes in the future.
- **Pull first, resolve locally, then push.** Conflicts are resolved on the client before pushing. The server additionally guards against races (see Push).
- **Everything is idempotent.** A sync interrupted at any point can be re-run safely.
- **Tombstones are records.** Deletes sync like edits and are retained on the server indefinitely in the MVP (no purging).

## Wire format

Record (deck or card):

```jsonc
{
  "id": "uuid-v4",
  "type": "deck" | "card",
  "deckId": "uuid-v4 | null",        // cards only
  "updatedAt": 1733300000000,         // client UTC ms
  "deletedAt": null,                  // client UTC ms or null (tombstone)
  "data": { /* type-specific fields, see data-models.md */ }
}
```

Server-returned records additionally carry `serverSeq` (integer).

### `GET /sync/changes?cursor=<int>&limit=<int ≤ 500>`

Returns records for the authenticated user with `serverSeq > cursor`, ordered by `serverSeq` ascending.

```jsonc
{ "records": [ /* with serverSeq */ ], "nextCursor": 1234, "hasMore": true }
```

Initial sync uses `cursor=0`. The client loops while `hasMore`.

### `POST /sync/push`

Body: `{ "records": [ ... ] }`, max **100 records** and **1 MB** per request. The client chunks.

Per-record result:

```jsonc
{ "id": "...", "status": "applied" | "conflict" | "rejected",
  "serverSeq": 1240,              // applied
  "serverRecord": { ... },        // conflict: the server's current version
  "error": "CLOCK_AHEAD" | "VALIDATION_FAILED" | "QUOTA_EXCEEDED" }  // rejected
```

Server rule for each incoming record, inside one SQLite transaction:

1. Validate with `zod`; reject `updatedAt > now + 5 min` with `CLOCK_AHEAD`.
2. If no existing record: insert, assign next `serverSeq` → `applied`.
3. If existing `updatedAt` **<** incoming: upsert, assign new `serverSeq` → `applied`.
4. If existing is byte-identical (same `updatedAt` and payload): no-op, return `applied` with the existing `serverSeq` (idempotent retry).
5. Otherwise (existing is newer, or equal `updatedAt` with different payload): do not write → `conflict` with `serverRecord`.

## Client algorithm

Hold a sync mutex (one sync at a time). Snapshot nothing globally; work per record.

1. **Pull.** Read `lastServerSeq` from the local `sync_state` table (stored **in the Drift DB**, never in SharedPreferences, so it can't outlive a wiped DB). Page through `/sync/changes` into an in-memory list. Do not apply yet.
2. **Resolve and apply in one Drift transaction.** For each pulled record `R`:
   - No local row with the same id → insert as clean (`isDirty = false`).
   - Local row exists and is clean → overwrite with `R`, clean.
   - Local row exists and is dirty → apply the conflict rules below.
   Then run the **orphan check** (below). Set `lastServerSeq` to the final pull cursor in the same transaction.
3. **Push.** Select all `isDirty = true` rows (includes freshly created backups and winners from step 2). Send in chunks of 100. For each result:
   - `applied` → mark clean **only if** the local row's `updatedAt` still equals the value that was pushed (the user may have edited during sync; those stay dirty).
   - `conflict` → someone pushed between our pull and push. Abort the push loop and restart from step 1.
   - `rejected` → leave dirty, surface the error code to the UI.
4. **Retry bound.** Restart from step 1 at most 3 times, then stop with "Sync incomplete — try again".
5. **Finish.** Record `lastSyncAt` for the UI. Our own pushed records will come back in the next pull; that is harmless because they will match local state.

## Conflict rules (local dirty row `L` vs pulled remote `R`, same id)

Define **content fields** for cards as `front`, `back`, `tags`. Everything else on a card (`dueAt`, `lastReviewedAt`, `algorithmType`, `algorithmStateJson`, `deckId`) is **scheduling/placement** data.

"Newer" means larger `updatedAt`. **Tie rule:** equal `updatedAt` with different data → remote wins.

| `L` | `R` | Result |
|---|---|---|
| edit | edit, content fields identical | Newer wins, **no backup** (this is the common review-on-two-devices case) |
| edit | edit, content differs | Newer wins as the active card. The loser's content is cloned into a **backup card** (below). |
| edit | tombstone | Newer wins. If `L` is newer, the card is restored and pushed. If `R` is newer, it stays deleted. **No backup** either way (a newer delete is explicit intent). |
| tombstone | edit | Newer wins, no backup. If `R` is newer, the card is restored (`deletedAt = null`). |
| tombstone | tombstone | Keep the earlier tombstone; clean. |
| deck (any) | deck (any) | Latest wins. **No backups for decks.** |

### Backup card

A new card with a new UUID v4, same `deckId` as the loser, `front = "[Conflict Backup YYYY-MM-DD HH:mm] " + loser.front` (UTC, `YYYY-MM-DD HH:mm`), `back`/`tags` copied from the loser, fresh scheduling state, `isConflictBackup = true`, `isDirty = true`.

- Created on the client that detects the conflict, in the same transaction as the resolution. The server never creates backups.
- Backups are ordinary cards after creation. If a backup card itself conflicts later, apply latest-wins **without** creating another backup (prevents backup chains).

### Orphan check

After applying pulled records, any non-deleted card whose deck is missing or tombstoned is moved to the **Recovered** deck and marked dirty. The Recovered deck has a deterministic id, `uuidv5("recovered", userId)`, so every device creates the same one and they never duplicate.

When a user deletes a deck locally, the same transaction soft-deletes all its cards (same `deletedAt`, all dirty).

## Limits

| Limit | Value |
|---|---|
| Pull page | ≤ 500 records |
| Push chunk | ≤ 100 records, ≤ 1 MB |
| `front` | ≤ 2,000 chars |
| `back` | ≤ 50,000 chars |
| Records per user | 50,000 (return `QUOTA_EXCEEDED` beyond this) |

## Web storage warning

Browsers can evict site storage, and unsynced Web data is then lost. On Web: call `navigator.storage.persist()` at startup, show an "N unsynced changes" banner whenever `isDirty` rows exist, and never imply that data is backed up until a sync succeeds. Also, because the cursor lives in the Drift DB, a wiped DB re-syncs from `cursor=0` cleanly.

If `sync_state.ownerUserId` differs from the signed-in user, the client must refuse to sync and ask the user to wipe local data first. Never merge two accounts' data.

## Required test matrix

Client tests use in-memory Drift and a fake server; server tests use in-memory SQLite. Share inputs and expected outputs via `contracts/sync-fixtures/*.json` so both sides agree.

1. First sync into an empty DB (multi-page pull, `hasMore` loop).
2. Push of new/edited cards and decks; rows become clean; edit-during-sync stays dirty.
3. Edit vs edit with differing content → winner correct, exactly one backup, backup is dirty and pushed.
4. Edit vs edit with identical content, different scheduling → no backup, newer wins.
5. Equal `updatedAt`, different content → remote wins, local preserved as backup.
6. Edit vs newer remote tombstone and older remote tombstone (both directions).
7. Local tombstone vs newer remote edit → card restored.
8. Deck deleted remotely while local dirty cards exist → cards land in the Recovered deck, deterministic id.
9. Server returns `conflict` on push → restart loop, bounded at 3.
10. Idempotent retry: same push twice produces no duplicate `serverSeq` bumps.
11. `CLOCK_AHEAD` rejection surfaces to UI and leaves rows dirty.
12. Interrupted sync (kill after pull, after partial push) followed by a clean re-run converges.
13. A conflicting backup card does not spawn a second backup.
14. Owner mismatch blocks sync.

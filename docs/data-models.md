# Data Models

## 1. Domain rules

- **IDs:** UUID v4 generated on the client at creation. Never auto-increment integers. (Exception: the Recovered deck uses a deterministic UUID v5, see `sync-protocol.md`.)
- **Timestamps:** UTC epoch milliseconds, stored as integers everywhere.
- **Card front:** plain text. Render it with a `Text` widget and **never** pass it through the Markdown renderer. Do not strip characters; text like `*args` or `<div>` must display literally. Limit: 2,000 chars.
- **Card back:** Markdown (headings, code blocks, lists, LaTeX math). Limit: 50,000 chars. Rendering rules:
  - Raw HTML is not rendered.
  - Remote images are not loaded (AI output is untrusted and image fetches leak the user's IP).
  - LaTeX needs an extension package; verify it supports all Tier 1 platforms before adopting.
- **Tags:** optional list of strings, stored as JSON text (`tagsJson`). Max 20 tags, 40 chars each.
- **Deletes:** soft only (`deletedAt`). See `sync-protocol.md` for tombstone behavior.

### AI enrichment modes (server-side prompts, selected by `mode`)

1. `SIDE_NOTE`: concise mnemonic, memory hook, or nuance, appended to the back as a quoted note. **MVP.**
2. `SUGGESTION`: alternative phrasings, cloze ideas, follow-up card recommendations. Later.
3. `BACKGROUND_DEFINITION`: structured explanation, etymology/context, concrete examples in Markdown. Later.

AI output is a suggestion; the user reviews and explicitly accepts it before it is written into a card.

### Spaced repetition

```dart
abstract interface class SpacedRepetitionEngine {
  String get type;                              // 'sm2' | 'fsrs' | 'leitner'
  SchedulingState initialState(DateTime now);
  ReviewResult review(SchedulingState state, Rating rating, DateTime now);
  // `now` is always injected. Never call DateTime.now() inside an engine.
}
```

- MVP implements `Sm2Engine` only. `FsrsEngine` (FSRS-5) and `LeitnerEngine` come later behind the same interface.
- Each card stores algorithm-agnostic scheduling data: `dueAt`, `lastReviewedAt`, `algorithmType`, `algorithmStateJson`.
- **Switching algorithms never changes `dueAt`.** A card whose `algorithmType` doesn't match the selected engine has its state re-initialized lazily at its next review. No schema change, no mass rewrite, nothing suddenly overdue.
- Scheduling fields sync as part of the card but are *not* content for conflict-backup purposes (see `sync-protocol.md`).

## 2. Local Drift schema

All times INTEGER (UTC ms). Booleans per Drift convention.

**decks**: `id` TEXT PK, `name`, `description` (nullable), `createdAt`, `updatedAt`, `deletedAt` (nullable), `isDirty` (default true)

**cards**: `id` TEXT PK, `deckId` TEXT (indexed), `front`, `back`, `tagsJson`, `dueAt`, `lastReviewedAt` (nullable), `algorithmType`, `algorithmStateJson`, `createdAt`, `updatedAt`, `deletedAt` (nullable), `isDirty` (default true), `isConflictBackup` (default false)

Index: `(deckId, dueAt)` for study queues; queries filter `deletedAt IS NULL`.

**sync_state**: `key` TEXT PK, `value` TEXT. Keys: `ownerUserId`, `lastServerSeq` (default `0`), `lastSyncAt`. Lives in the Drift DB on purpose: the cursor must never outlive the data it describes.

Every syncable table sets `isDirty = true` on any local insert, update, or soft-delete, and sets `false` only after the server confirms (or a pulled record is applied).

Platform connection: `core/database/` uses conditional imports. Native uses `NativeDatabase` (`sqlite3_flutter_libs`); Web uses `WasmDatabase`. Tests use `NativeDatabase.memory()`.

## 3. Server SQLite schema (`backend/migrations/`)

Pragmas on open: `journal_mode=WAL`, `synchronous=NORMAL`, `foreign_keys=ON`, `busy_timeout=5000`.

```sql
CREATE TABLE users (
  id            TEXT PRIMARY KEY,           -- uuid
  email         TEXT NOT NULL UNIQUE,       -- lowercased
  password_hash TEXT NOT NULL,              -- argon2id
  created_at    INTEGER NOT NULL
);

CREATE TABLE refresh_tokens (
  id          TEXT PRIMARY KEY,
  user_id     TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  family_id   TEXT NOT NULL,                -- rotation family; reuse of a revoked token revokes the family
  token_hash  TEXT NOT NULL UNIQUE,         -- sha256 of the opaque token
  expires_at  INTEGER NOT NULL,
  revoked_at  INTEGER,
  created_at  INTEGER NOT NULL
);

CREATE TABLE seq_counter (
  id    INTEGER PRIMARY KEY CHECK (id = 1),
  value INTEGER NOT NULL
);
INSERT INTO seq_counter VALUES (1, 0);

CREATE TABLE records (
  user_id    TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id         TEXT NOT NULL,
  type       TEXT NOT NULL CHECK (type IN ('deck','card')),
  deck_id    TEXT,
  payload    TEXT NOT NULL,                 -- validated JSON (`data`)
  updated_at INTEGER NOT NULL,              -- client clock; LWW only
  deleted_at INTEGER,
  server_seq INTEGER NOT NULL,              -- server-assigned, monotonic
  PRIMARY KEY (user_id, id)
);
CREATE INDEX records_user_seq ON records (user_id, server_seq);

CREATE TABLE user_secrets (
  user_id       TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider      TEXT NOT NULL,              -- 'gemini'
  ciphertext    BLOB NOT NULL,
  iv            BLOB NOT NULL,              -- 12 bytes
  auth_tag      BLOB NOT NULL,              -- 16 bytes
  wrapped_dek   BLOB,                       -- KMS mode only
  key_version   TEXT NOT NULL,              -- master key / KMS key version, for rotation
  key_last_four TEXT NOT NULL,
  updated_at    INTEGER NOT NULL,
  PRIMARY KEY (user_id, provider)
);

CREATE TABLE usage_daily (
  user_id  TEXT NOT NULL,
  day      TEXT NOT NULL,                   -- YYYY-MM-DD UTC
  ai_calls INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, day)
);
```

Assigning `serverSeq`: inside the push transaction, `UPDATE seq_counter SET value = value + 1 RETURNING value`. With a single Node process and `better-sqlite3`'s synchronous transactions this is safe and gapless enough; gaps are harmless because clients only compare with `>`.

Migrations are forward-only numbered `.sql` files applied at startup inside a transaction, tracked in a `schema_migrations` table.

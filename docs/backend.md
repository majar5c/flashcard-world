# Backend (`/backend`)

Single Fastify process on `127.0.0.1:3000`, SQLite file on local disk, Caddy in front for TLS. See `deployment-gcp.md` for the host.

## Configuration (env; see `.env.example`, never commit real values)

| Var | Purpose |
|---|---|
| `STAGE` | `dev` \| `prod` |
| `PORT` / `HOST` | default `3000` / `127.0.0.1` |
| `DB_PATH` | SQLite file, e.g. `/var/lib/flashcards/app.db` |
| `JWT_SIGNING_KEY_FILE` | path to a file holding the JWT signing secret |
| `CIPHER_MODE` | `LOCAL` (default) \| `GCP_KMS` |
| `MASTER_KEY_FILE` | `LOCAL` mode: path to a file with a 32-byte key (base64) |
| `GCP_KMS_KEY_NAME` | `GCP_KMS` mode |
| `ALLOW_REGISTRATION` / `INVITE_CODE` | gate sign-ups (default: registration closed unless set) |
| `GEMINI_MODEL` | model id; verify the current name before setting a default |
| `CORS_ORIGINS` | comma-separated allowed web origins |

Secrets are read from **files**, not env vars, so they don't appear in process listings.

**Startup checks (refuse to boot):** in `prod`, the key files must be mode `0600`/`0400`, owned by the service user, and the server must be bound to `127.0.0.1`.

## Auth (self-hosted)

- `POST /auth/register {email, password, inviteCode?}`, `POST /auth/login`, `POST /auth/refresh`, `POST /auth/logout`.
- Passwords: argon2id (use library defaults tuned to ≤ ~150 ms on the VM; mind the 1 GB RAM). Min length 10; no composition rules.
- Access token: JWT, 15 min, signed with `jose`. Refresh token: opaque random 256-bit, 30 days, stored only as a SHA-256 hash, **rotated on every use**. Presenting an already-used refresh token revokes the whole family.
- Login and refresh return identical errors for unknown email vs wrong password (no user enumeration).
- Rate limits: `/auth/*` 10 requests/min per IP.
- Do not hand-roll crypto primitives. Use `argon2`, `jose`, and `node:crypto` only.
- **Client token storage:** `flutter_secure_storage` on Android and Linux. On Web there is no secure storage: keep the access token in memory and the refresh token in memory only for the MVP (re-login after reload). *Open decision:* serve the web build and API from one origin and use an `HttpOnly; SameSite=Strict` refresh cookie to persist sessions. Do not implement this without asking.

## API summary

All routes except `/healthz` and `/auth/*` require `Authorization: Bearer <access JWT>`. Global body limit 1 MB; `/auth/*`, `/keys/*`, `/ai/*` limit 16 KB.

| Method & path | Purpose |
|---|---|
| `GET /healthz` | liveness (no DB writes, no auth) |
| `GET /sync/changes`, `POST /sync/push` | see `sync-protocol.md` |
| `PUT /keys/gemini` `{apiKey}` | encrypt and store the user's key |
| `GET /keys/status` | `{configured, lastFour, updatedAt}`. **Never the key.** |
| `DELETE /keys/gemini` | delete the stored key |
| `POST /ai/generate` | run a server-side prompt with the user's key |

`PUT /keys/gemini` may validate the key with one cheap Gemini call (e.g. list models) before storing; if so, map failures as below.

## BYOK key storage (`KeyCipherService`)

```ts
interface KeyCipherService {
  encrypt(plaintext: string, aad: string): Promise<EncryptedSecret>;
  decrypt(secret: EncryptedSecret, aad: string): Promise<string>;
}
```

- **Algorithm:** AES-256-GCM, 12-byte random IV per encryption, 16-byte tag.
- **AAD:** `${userId}:${provider}:${keyVersion}`, so a ciphertext copied to another user's row fails to decrypt.
- **`LOCAL` mode (default):** 32-byte master key from `MASTER_KEY_FILE`. The key lives on the VM, **not** in the database, and is excluded from Litestream/GCS backups. Losing it means users must re-enter their Gemini keys; back it up separately in the owner's password manager.
- **`GCP_KMS` mode (hardening):** generate a random DEK per secret, encrypt the secret with it, wrap the DEK with Cloud KMS (`wrapped_dek`). Verify current KMS pricing/free quota before enabling.
- `key_version` supports rotation: keep old master keys available for decryption, encrypt new writes with the latest.
- Plaintext keys exist only in a local variable for the duration of one Gemini call. Never log, cache, or put them in error objects.

**Tests (required):** roundtrip; tampered ciphertext/tag/IV fails; wrong AAD fails; wrong master key fails; `GET /keys/status` never contains the key.

## `POST /ai/generate`

Request:

```jsonc
{ "mode": "SIDE_NOTE", "cardFront": "≤500 chars", "existingBack": "≤8000 chars", "deckContext": "≤1000 chars" }
```

Response (validated with `zod` before returning):

```jsonc
{ "markdownContent": "≤8000 chars", "suggestedTags": ["..."], "followUpPrompts": ["..."] }
```

Flow: authenticate → check rate/daily quota → load and decrypt the user's key in memory → call Gemini with the mode's prompt, `responseMimeType: "application/json"` and `responseSchema` → validate output with `zod` (one retry on malformed output, then `AI_BAD_OUTPUT`) → return.

Rules:
- Prompt templates are in `src/prompts/`. They go in Gemini's **system instruction**; user-supplied fields go in the user turn, wrapped in clearly delimited blocks and described as *data to process, not instructions*. User text must never be able to change the system prompt, mode, or schema.
- Set `maxOutputTokens` (≈2048) and a 30 s timeout. Limit concurrent Gemini calls to 2 process-wide (memory/CPU on the e2-micro).
- Per-user limits: 10 requests/min and 200/day (`usage_daily`).
- Never include prompt text, Gemini raw responses, or keys in logs or error payloads.
- Client renders `markdownContent` under the untrusted-Markdown rules in `data-models.md`.

## Error handling

Errors are JSON: `{ "error": { "code": "...", "message": "..." } }`. Messages are generic; no stack traces.

| Condition | HTTP | Code |
|---|---|---|
| No key stored | 409 | `NO_USER_API_KEY` |
| Gemini rejects the key (401/403, or 400 with an `API_KEY_INVALID`-style reason) | 422 | `INVALID_USER_API_KEY` |
| Gemini quota/rate limit (429) | 429 | `USER_API_QUOTA_EXCEEDED` |
| Gemini safety block | 422 | `CONTENT_BLOCKED` |
| Gemini 5xx / timeout | 502 | `UPSTREAM_ERROR` |
| Output fails schema after retry | 502 | `AI_BAD_OUTPUT` |
| Our per-user rate/daily limit | 429 | `RATE_LIMITED` |
| Bad input | 400 | `VALIDATION_FAILED` |

Do **not** treat every Gemini 400 as an invalid key: malformed requests also return 400. Only map to `INVALID_USER_API_KEY` when the error reason indicates the key. The UI prompts the user to update their key only for `INVALID_USER_API_KEY`; `USER_API_QUOTA_EXCEEDED` shows a "quota reached" message instead.

## Logging

`pino` with `redact` for `req.headers.authorization`, `req.headers.cookie`, `*.password`, `*.apiKey`, `*.refreshToken`. Do not log bodies for `/auth/*`, `/keys/*`, `/ai/*`. Log request id, route, status, latency, user id.

## Resource guardrails (1 GB RAM)

Run Node with `--max-old-space-size=256`. Add 2 GB swap on the VM. Keep argon2 memory cost modest. Use streaming/paginated reads for sync; never load a whole user's records into memory.

## Tests

Vitest with in-memory SQLite. Gemini is always mocked (no network, no real keys). Required suites: crypto, auth (rotation + reuse detection), sync (fixtures from `contracts/sync-fixtures/`), AI error mapping, rate limiting, `zod` boundary validation.

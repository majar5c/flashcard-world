# AGENTS.md

Local-first, cross-platform flashcard app with BYOK AI card enrichment (Gemini first).
Flutter client + a small Node/TypeScript API on a single GCP e2-micro VM.

Detailed specs live in `docs/`. **Read the relevant doc before changing that area.**

| Doc | Read before touching |
|---|---|
| `docs/data-models.md` | Drift tables, card/deck rules, SRS engines, server DB schema |
| `docs/sync-protocol.md` | Anything in `features/sync`, `/sync/*` endpoints, conflict logic |
| `docs/backend.md` | API endpoints, auth, BYOK key storage, AI generation, error codes |
| `docs/deployment-gcp.md` | VM setup, Caddy, systemd, backups, cost guardrails |

---

## Architecture rules (non-negotiable)

1. **Local-first.** Widgets and domain code read/write only the local Drift database. Network access is confined to `features/auth`, `features/sync`, `features/ai_generator`, and key management in `features/settings`, all via `core/network/ApiClient`.
2. **Manual sync only.** Sync runs only when the user triggers `SyncController.syncNow()`. No timers, background sync, push triggers, or WebSockets.
3. **Server owns prompts and keys.** Prompt templates live only in `backend/src/prompts/`. User Gemini keys are encrypted at rest and decrypted only in server memory during a generation request. Keys are never returned to the client.
4. **Platforms.** Tier 1: Android, Linux desktop, Web. Tier 2: iOS, macOS, Windows (do not add Tier 2 code yet, but keep shared code free of `dart:io` and platform-specific imports so it compiles later).
5. **Free-tier cost target.** One e2-micro VM (1 GB RAM, shared 0.25 vCPU), SQLite, one Node process, no Docker on the VM, no paid managed services. Anything adding recurring cloud cost needs human approval.

## Tech stack

**Frontend (`/app`, Flutter/Dart)**
- State: `flutter_riverpod` + `riverpod_annotation` (`@riverpod` codegen)
- Routing: `go_router`
- Models: `freezed` + `json_serializable`
- Local DB: `drift` + `drift_dev`; `sqlite3_flutter_libs` (native), `WasmDatabase` with `sqlite3.wasm` + `drift_worker.js` in `app/web/` (Web)
- HTTP: `dio` with an auth interceptor that refreshes tokens once on 401
- Auth: plain REST calls to our own `/auth/*` endpoints via `dio` (no Cognito/Amplify; they have weak Linux support)
- Token storage: `flutter_secure_storage` on Android/Linux; see `docs/backend.md` §Auth for Web
- Markdown: `flutter_markdown_plus` (the original `flutter_markdown` is discontinued) plus a LaTeX extension
- IDs: `uuid`

**Backend (`/backend`, Node.js current LTS ≥ 22, TypeScript strict)**
- HTTP: Fastify 5, `zod` for every request/response boundary
- DB: SQLite via `better-sqlite3` (WAL mode), plain SQL migrations in `backend/migrations/`
- Auth: `argon2` (argon2id) + `jose` (JWT)
- AI: `@google/genai`, structured output via `responseSchema`; model name from env, never hardcoded
- Crypto: `KeyCipherService` (AES-256-GCM; `LOCAL` and `GCP_KMS` modes)
- Tests: Vitest. Logging: `pino` with redaction.
- Reverse proxy/TLS: Caddy. Process manager: systemd. Backups: Litestream to GCS.

**Package rule:** before adding any dependency, confirm on pub.dev/npm that it is maintained and (for Flutter) supports every Tier 1 platform. Pin versions. If unsure, ask.

## Repository layout

```text
/
├── AGENTS.md                     # this file (symlink CLAUDE.md -> AGENTS.md)
├── docs/                         # specs listed above
├── contracts/sync-fixtures/      # JSON fixtures shared by client and server sync tests
├── app/
│   ├── lib/
│   │   ├── core/
│   │   │   ├── database/         # Drift tables, DAOs, conditional native/web connection
│   │   │   ├── network/          # ApiClient (dio), auth interceptor
│   │   │   ├── router/
│   │   │   └── algorithms/       # SpacedRepetitionEngine + Sm2Engine (later Fsrs, Leitner)
│   │   ├── features/{auth,decks,flashcards,ai_generator,settings,sync}/
│   │   └── main.dart
│   ├── web/                      # sqlite3.wasm, drift_worker.js
│   └── test/
├── backend/
│   ├── migrations/
│   ├── src/
│   │   ├── server.ts
│   │   ├── routes/               # auth.ts, sync.ts, keys.ts, ai.ts, health.ts
│   │   ├── services/             # cipher.ts, gemini.ts, db.ts, rateLimit.ts
│   │   └── prompts/              # server-only prompt templates
│   ├── tests/
│   └── .env.example
├── deploy/                       # Caddyfile, systemd unit, litestream.yml, deploy.sh (see docs)
└── .github/workflows/ci.yml
```

## Build order (work one phase at a time; stop and report at the end of each)

0. **Scaffold:** both projects, npm scripts and `flutter` tooling listed under Commands, `.gitignore`, `.env.example`, CI running all verification commands. No features yet.
1. **Client local core (works fully offline):** Drift schema (native + web), repositories, deck/card CRUD, `SpacedRepetitionEngine` + `Sm2Engine`, review UI, tests.
2. **Backend core:** migrations, auth, `KeyCipherService` with tests, key endpoints, health check.
3. **Sync:** server `/sync/*` and client `SyncController`, implementing the full test matrix in `docs/sync-protocol.md`.
4. **Auth UI, settings, key management, AI generation** (`SIDE_NOTE` mode only).
5. **Later (do not start unless asked):** `SUGGESTION` and `BACKGROUND_DEFINITION` modes, `FsrsEngine`, `LeitnerEngine`, KMS mode, Tier 2 platforms.

## Commands

Phase 0 must create any of these that do not exist yet.

```bash
# /app: run after changing Drift tables, Riverpod providers, or Freezed models
dart run build_runner build --delete-conflicting-outputs
dart format --set-exit-if-changed .
flutter analyze            # must report 0 issues
flutter test               # Drift tests use NativeDatabase.memory(); SRS tests inject a clock

# /backend
npm run typecheck && npm run lint
npm test
npm run build
```

## Definition of done

A task is done only when:
- All commands above pass for every area you touched. If you cannot run one, say so explicitly; never claim it passed.
- New behavior has tests. Required coverage: crypto roundtrip/tamper/wrong-AAD, every row of the sync test matrix, SM-2 math with an injected clock, auth refresh rotation, and Gemini error mapping.
- No `dart:io` (or other platform-specific import) in shared UI/domain code; use conditional imports.
- No plaintext secrets in code, tests, logs, fixtures, or commits.
- Docs in `docs/` are updated if you changed behavior they describe.

## Boundaries

**Always**
- Generate UUID v4 on the client; use UTC epoch milliseconds (integers) for all timestamps.
- Soft-delete synced rows (`deletedAt`); set `isDirty = true` on every local insert/update/soft-delete.
- Validate with `zod` at every server boundary; return the error codes defined in `docs/backend.md`.
- Treat all user-supplied text (including `deckContext`, `existingBack`) and all AI output as untrusted.
- Work on a branch, make small Conventional Commits, one logical change each. Never force-push.

**Ask the human first**
- Running anything that mutates cloud state (`gcloud ... create/delete/set`, `deploy.sh`, DNS changes) or anything that costs money.
- Adding dependencies outside the stack above, or changing the sync protocol, synced-table schemas, or the public API contract.
- Deleting files or rewriting history.

**Never**
- Use `isar`, `hive`, or `sqflite`. Drift only.
- Add background sync, timers, FCM sync triggers, or WebSocket listeners.
- Hardcode prompts in Flutter, or put prompt text in API errors or logs.
- Log, print, or persist plaintext Gemini keys or passwords anywhere (logs, DB, Drift, crash reports, tests).
- Hard-delete synced rows locally before they have synced.
- Bind the API server to a public interface (it listens on `127.0.0.1`; Caddy fronts it).

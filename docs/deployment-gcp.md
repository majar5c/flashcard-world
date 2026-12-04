# Deployment: GCP e2-micro

This is a **runbook for the human**. The agent writes the files in `deploy/` but must not run `gcloud` mutations, `deploy.sh`, or change DNS without asking.

## Target

- 1× `e2-micro` (1 GB RAM, 2 shared vCPUs with 0.25 vCPU sustained), Debian 12, 30 GB standard persistent disk.
- Free-tier eligibility has been limited to specific US regions (`us-west1`, `us-central1`, `us-east1`) with small monthly egress allowances. **Verify current terms before creating anything.** Note that external IPv4 addresses may incur a small charge outside the free tier.
- No HA: one VM is a single point of failure. Acceptable for this app because the client is local-first; users keep working offline when the server is down.

## Layout on the VM

```text
/opt/flashcards/            app code (dist/, node_modules/, package.json), owned by root, read-only to the service
/var/lib/flashcards/        app.db (+ -wal, -shm), owned by `flashcards`
/etc/flashcards/env         non-secret config (EnvironmentFile)
/etc/flashcards/*.key       jwt signing key, master key; mode 0400, owner `flashcards`
```

## One-time setup checklist

1. Create the VM with a dedicated service account (no default compute SA). Grant it `roles/storage.objectAdmin` on the backup bucket **only**. Ensure the VM access scopes allow Cloud Storage writes.
2. Firewall: allow 80/443 from anywhere; SSH from your IP only (or use IAP). Nothing else. The API port 3000 is never exposed.
3. DNS: point a hostname (own domain or a free dynamic-DNS name) at the VM's external IP.
4. Install: Node.js LTS, Caddy, Litestream, `unattended-upgrades`. Create a 2 GB swap file.
5. Create the `flashcards` system user (no shell). Generate the JWT and master keys on the VM (`openssl rand -base64 32`), `chmod 0400`, and **copy the master key to your password manager**. It is not in backups.
6. Install the files from `deploy/`, enable `caddy`, `flashcards`, and `litestream` services.
7. Create a GCP **budget alert** (e.g. $1) so any surprise charge is noticed.

## `deploy/Caddyfile`

```text
api.example.com {
    encode zstd gzip
    reverse_proxy 127.0.0.1:3000
}
```

Caddy obtains and renews TLS certificates automatically.

## `deploy/flashcards.service`

```ini
[Unit]
Description=Flashcards API
After=network.target

[Service]
User=flashcards
WorkingDirectory=/opt/flashcards
EnvironmentFile=/etc/flashcards/env
ExecStart=/usr/bin/node --max-old-space-size=256 dist/server.js
Restart=always
RestartSec=3
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
ReadWritePaths=/var/lib/flashcards

[Install]
WantedBy=multi-user.target
```

## `deploy/litestream.yml`

```yaml
dbs:
  - path: /var/lib/flashcards/app.db
    replicas:
      - url: gcs://YOUR_BUCKET/flashcards
```

Run Litestream as a systemd service. Fallback if you prefer no extra daemon: nightly `sqlite3 app.db ".backup /tmp/app.bak"` then upload to GCS.

**Restore drill (do this once before trusting backups):** on a scratch machine, `litestream restore` into a new file, start the server against it with a copy of the master key, and confirm a test user can decrypt their stored key and pull their records.

## Deploys (`deploy/deploy.sh`)

Build in CI or locally, **not on the VM** (1 GB RAM). The script should:

1. `npm ci && npm run build` locally.
2. `rsync` `dist/`, `package.json`, `package-lock.json`, and `migrations/` to `/opt/flashcards`.
3. On the VM: `npm ci --omit=dev` (use prebuilt `better-sqlite3` binaries; if it must compile, build elsewhere on linux/x64 and ship `node_modules`).
4. `sudo systemctl restart flashcards`, then poll `/healthz`.

Migrations run at startup; take a Litestream-confirmed snapshot (or `.backup`) before deploying a migration.

## Hosting the Flutter Web build

Either serve it from Caddy on a second hostname (`root * /var/www/app` + `file_server`) or use any static host. Add that origin to `CORS_ORIGINS`.

Drift's Web storage works best with OPFS, which may require cross-origin isolation headers (`Cross-Origin-Opener-Policy: same-origin`, `Cross-Origin-Embedder-Policy: require-corp`); otherwise Drift falls back to IndexedDB. **Check Drift's current web docs** before choosing. If you enable COEP, the API must respond with CORS/CORP headers that permit the web origin.

## Cost guardrails

- No Cloud SQL, load balancers, Cloud NAT, or Cloud Run additions without approval.
- Keep logs local (journald with a size cap); don't ship them to paid logging services.
- Gemini usage is billed to the user's own key, not to the project.

## When you outgrow it

First move to `e2-small`/`e2-medium` (same deploy). Only consider Postgres if you need multiple server instances; the sync protocol and API contract do not change.

# Moving an instance to another VM

The migration unit is the **backup archive + the app's `.env`** — not
Docker volumes. Volumes are re-created fresh on the new host; the
archive carries the database and uploaded files, and `.env` carries the
keys that make them readable.

> **Why `.env` must travel:** each app encrypts sensitive columns at
> rest (e.g. stored AI provider keys) with the Fernet key generated at
> install time (`CAREER_DATA_KEY` / `SA_DATA_KEY` / `HA_DATA_KEY`,
> kept in the app's `.env`, mode `0600`). Restoring a database onto an
> install with a different data key leaves those columns
> undecryptable. Copy the old `.env` first; adjust host-specific
> values afterwards.

## Runbook (per app)

On the **old** VM:

```bash
cd ~/career-assistant            # or study-assistant / health-assistant
bash scripts/backup.sh           # → backups/career-assistant-<ts>.tar.gz
# also secure the env file — it is deliberately NOT in the archive:
cp docker/.env /tmp/career.env.backup   # health: cp .env /tmp/health.env.backup
```

Transfer both to the new VM (scp/rsync, or the off-host remote if
`BACKUP_REMOTE`-style targets are configured — archives uploaded there
can be pulled from anywhere).

On the **new** VM:

```bash
# 1. install the current release (creates dirs, compose, a fresh .env)
curl -fsSL https://neuronection.com/install/career.sh | bash -s -- --env-only

# 2. replace the generated .env with the OLD one (keys must match the data)
cp /tmp/career.env.backup ~/career-assistant/docker/.env && chmod 600 ~/career-assistant/docker/.env

# 3. fix host-specific values inside it (editor): public URL / ports

# 4. start the stack, then restore the data over it
cd ~/career-assistant && docker compose -p career-assistant up -d
bash scripts/restore.sh /path/to/career-assistant-<ts>.tar.gz

# 5. verify
curl -fsSL https://github.com/neuronection/self-host/releases/latest/download/check.sh | bash
```

Same shape for study (`study-assistant`, `docker/.env`) and health
(`health-assistant`, `.env` at the install root, `--app-url` for its
public URL). Repeat per app; order doesn't matter.

## After the move

- **DNS cutover**: point the hostname (or DHCP name) at the new VM.
  The apps validate the `Host` header against the public URL — make
  the public URL and DNS agree.
- **Users re-login** if you regenerated session keys (fresh `.env`);
  if you carried the old `.env` wholesale, sessions survive.
- **Rollback window**: keep the old VM stopped (not deleted) for a few
  days. It still holds the original volumes; `docker compose up` on it
  restores service instantly if anything went wrong.
- **Backups on the new host**: set the off-host backup target
  (`BACKUP_REMOTE` / SA equivalents / health's `BACKUP_DESTINATION`)
  and run one `backup.sh` to prove the loop.

## Should data live on a special volume?

No special mount is required. Best practice:

- keep the shipped **named volumes** on **local disk** (never NFS or a
  synced folder — Docker volume locking and Postgres durability suffer);
- treat the **off-host backup** as the canonical copy of your data
  (that archive is what makes any VM replaceable, not the volume);
- a dedicated data disk is optional infrastructure (move Docker's
  `data-root`), not an app requirement — the apps don't reference a
  host path.

## Direct volume copy (fallback only)

With the stack **stopped** and identical app versions on both VMs, a
named volume can be tarred and re-imported. This is brittle (Postgres
major version, UID mappings, compose labels must all match) and skips
the consistency a `pg_dump` gives you. Prefer the runbook above;
reaching for this only makes sense when the old VM cannot run
`backup.sh` anymore.

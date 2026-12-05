# Moving an instance to another VM

The migration unit is the **backup archive** — not Docker volumes. The
archive carries the database, the app's uploaded data (when stored
locally) and its `.env` (mode `0600`); volumes are re-created fresh on
the new host.

> **Why `.env` travels with the archive:** each app encrypts sensitive
> columns at rest (e.g. stored AI provider keys) with the Fernet key
> generated at install time (`CAREER_DATA_KEY` / `SA_DATA_KEY` /
> `HA_DATA_KEY`, kept in the app's `.env`, mode `0600`). Restoring a
> database onto an install with a different data key leaves those
> columns undecryptable. `restore.sh --with-env` writes the archived
> env *beside* the live file (never over it, mode `0600`) and prints a
> key-level diff; merge the keys you need by hand.

> **The archive is secret material.** It contains the app's `.env`, so
> treat every copy as a secret and encrypt off-host copies. The backup
> scripts refuse to upload an env-bearing archive unencrypted: set an
> age recipient (`BACKUP_AGE_RECIPIENT`; study also accepts
> `SA_BACKUP_AGE_RECIPIENT`) or health's `BACKUP_ENCRYPTION_KEY`
> before the first off-host copy. If you must copy an archive by hand,
> encrypt it first and keep the private key off the VM.

## Existing installs: legacy `docker/.env` → root `.env`

Career and study installs created before the family env contract keep
the live env file at the legacy `docker/.env`; health has always used the root
`.env`. The next `--upgrade` (the bootstrap one-liner, which hands off
to the new release's `scripts/update.sh`) migrates `docker/.env` to
`.env` and leaves the old legacy `docker/.env` in the pre-upgrade tree, so
`--rollback` still restores the previous install. After the migration,
edit the root `.env`; the legacy `docker/.env` is only the old copy.

## Runbook (per app)

On the **old** VM:

```bash
cd ~/career-assistant            # or study-assistant / health-assistant
bash scripts/backup.sh           # → backups/career-assistant-<ts>.tar.gz[.age]
```

The archive contains `database.dump`, the app's data/uploads volume
(when the app stores files locally), the env file (mode `600`),
`installer.json` and `manifest.json`. Transfer the **encrypted** archive
to the new VM
(scp/rsync, or pull it from the configured off-host target:
`BACKUP_REMOTE` / study's equivalents / health's `BACKUP_DESTINATION`).

On the **new** VM:

```bash
# 1. install the current release. The env flag is an install flag, not a
#    bootstrap flag: forward it after the bootstrap's -- separator. It
#    writes the env file and stops without starting the stack.
curl -fsSL https://neuronection.com/install/career.sh | bash -s -- -- --env-only

# 2. start the stack the restore needs
cd ~/career-assistant
bash scripts/install.sh

# 3. restore the data; --with-env writes the archived env beside the live one
bash scripts/restore.sh /path/to/career-assistant-<ts>.tar.gz --with-env

# 4. review the key-level diff restore printed, merge the archived secret
#    values you need (data key, provider keys) into the live root `.env`,
#    keeping the new install's database credentials and host-specific
#    values; then restart and delete .env.restored (mode 600)
bash scripts/install.sh

# 5. verify
curl -fsSL https://github.com/neuronection/self-host/releases/latest/download/check.sh | bash
```

Repeat per app with that product's installer (`study.sh`, `health.sh`)
and install directory; order doesn't matter. The restore mode and
confirmation flag differ per product:

### Career — in place

The command above restores into the live install and replaces the
current database contents and uploads volume. It needs no extra
confirmation flag.

### Study — in place, explicit `--yes`

Paths are the same (`~/study-assistant`, `.env`), but the
restore requires the explicit confirmation flag `--yes`:

```bash
cd ~/study-assistant
bash scripts/restore.sh /path/to/study-assistant-<ts>.tar.gz --with-env --yes
```

It replaces the database and data volume in place.

### Health — throwaway target, never the live database

Health's restore never writes into the live database. It restores into
a new, empty, explicitly disposable database, verifies it, and leaves
the cutover to you:

```bash
cd ~/health-assistant
bash scripts/restore.sh /path/to/health-assistant-<ts>.tar.gz \
  --target neuronection_health_restored --with-env --yes
```

`--target` must name a fresh throwaway database (the example is
`neuronection_health_restored`); the script refuses the live
`POSTGRES_DB` and the test database. `--yes` is the non-interactive
confirmation. `--with-env` writes `.env.restored` beside the live
root `.env`. After the verification passes, follow the cutover steps
the script prints: stop the writers, point `POSTGRES_DB` in `.env` at
the restored database (and `HA_DATABASE_URL` if you set it explicitly),
and start the stack. The restore does not touch the uploads volume or
object storage — when the instance uses local storage, restore
`uploads.tar.gz` from the archive separately. Health's archive omits
`BACKUP_ENCRYPTION_KEY` when that key encrypted the archive; supply it
from your vault.

## After the move

- **DNS cutover**: point the hostname (or DHCP name) at the new VM.
  The apps validate the `Host` header against the public URL — make
  the public URL and DNS agree.
- **Users re-login** if you regenerated session keys; if you merged
  the archived session keys into the live `.env`, sessions survive.
- **Rollback window**: keep the old VM stopped (not deleted) for a few
  days. It still holds the original volumes; `docker compose up` on it
  restores service instantly if anything went wrong.
- **Backups on the new host**: set the off-host backup target
  (`BACKUP_REMOTE` / study's equivalents / health's
  `BACKUP_DESTINATION`) and run one `backup.sh` to prove the loop.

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

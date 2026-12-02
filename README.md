# Self-hosting Neuronection

Three apps, one honest story. Pick the path that matches your machine —
every path below is the same three-line installer, just with different
expectations.

| Tier | Who it's for | What you get |
|---|---|---|
| **Simple self-host** | a small machine, home LAN | `curl \| bash` per app; plain HTTP on a per-app port; password login; VPN for remote access |
| **Power self-host** | web-server admins | the same installers behind **your own** reverse proxy with TLS; passkeys + Web Push live |
| **Desktop apps** | everyone else | the desktop downloads at neuronection.com — not this repo |

## Quick start

Each app installs and starts with one command. Per-product default ports
(health **8090**, study **8091**, career **8092**) mean one, two or all
three apps coexist on one host with **no flags at all**:

```bash
curl -fsSL https://neuronection.com/install/health.sh | bash   # → http://<host>:8090
curl -fsSL https://neuronection.com/install/study.sh  | bash   # → http://<host>:8091
curl -fsSL https://neuronection.com/install/career.sh | bash   # → http://<host>:8092
```

Secrets (database passwords, session keys, health's VAPID pair) are
generated automatically — you are never asked for a key. The only prompt
in the whole flow is health's one "Public App URL" question, whose
default (`http://<hostname>:8090`) already works on the machine's own
name; `--app-url` skips it.

## Is my host set up right?

```bash
curl -fsSL https://neuronection.com/install/check.sh | bash
```

`check.sh` is a **read-only** alignment verifier: ports vs the family
table, health endpoints, installed versions vs the compatibility matrix,
proxy posture. It never changes anything. `--json` for scripts; exit `2`
means something is misaligned and the report names it.

## Docs

- [`docs/co-location.md`](docs/co-location.md) — several apps on one
  host: the port table, hostnames, VPN access, plain-HTTP limitations.
- [`docs/byo-proxy.md`](docs/byo-proxy.md) — putting the apps behind
  your own reverse proxy (TLS, headers, WebSocket, uploads): what the
  apps need from it, with nginx and Caddy samples.
- [`docs/compatibility.md`](docs/compatibility.md) — which versions
  `check.sh` knows about and what it checks.
- [`docs/migration.md`](docs/migration.md) — moving an instance to
  another VM: backup (the archive includes `.env`) → restore with
  `--with-env` → merge the key-level diff; why the data key must
  travel with the archive.

## Operating an install

Every app ships its own lifecycle scripts in the install directory:

```bash
bash scripts/backup.sh          # per-app backup
bash scripts/update.sh          # update (extract new bundle first)
bash scripts/uninstall.sh       # remove containers; keeps your data
bash scripts/uninstall.sh --purge   # …and delete this app's volumes (asks)
```

## Repository layout

```text
check.sh            read-only alignment verifier (self-contained)
matrix.tsv          the compatibility matrix (generated in dev, embedded in check.sh)
docs/               co-location, byo-proxy, compatibility
tests/run.sh        the check.sh wall: 21 cases, fake docker + fake curl
```

`check.sh` needs bash, docker, python3 and curl. Everything here is
Apache-2.0; every release ships `SHA256SUMS` — read the script before
you pipe it.

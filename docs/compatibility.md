# Compatibility matrix

`check.sh` embeds this table at release time (from [`matrix.tsv`](../matrix.tsv)).
Products release independently of this repo, so the matrix expresses a
**floor**, not a ceiling:

- installed version **≥ `min`** → passes (per-app cookie names present)
- installed version **< `min`** → `check.sh` reports a problem with the
  upgrade path (these releases shared cookie names; co-located apps on
  one hostname log each other out)
- installed version **newer than `max`** → warning only — refresh
  `check.sh` to the newest release when convenient

| App | Install dir | Env file | Health path | Default port | min version | max known |
|---|---|---|---|---|---|---|
| career | `~/career-assistant` | `docker/.env` | `/health` | 8092 | **0.18.3** | 0.18.3 |
| study | `~/study-assistant` | `docker/.env` | `/api/v1/health` | 8091 | **0.14.3** | 0.14.3 |
| health | `~/health-assistant` | `.env` | `/health` | 8090 | **0.11.2** | 0.11.2 |

`min` versions are the first releases with per-app cookie prefixes
(`career_*` / `sa_*` / `ha_*`). Cookies are scoped by hostname — ports
are ignored by browsers — so pre-fix apps sharing the old family names
log each other out on a co-located host. Older installs also get the
old names expired automatically on their first request after the
upgrade.

## What check.sh verifies

| Check | Pass | Problem |
|---|---|---|
| compose project exists, running | ✓ | stopped → note |
| published port vs table | default or deliberate override (note) | two apps on one port → problem |
| `GET 127.0.0.1:<port><health path>` | 200 | anything else → problem |
| version vs matrix | ≥ min (newer → warning) | < min → problem |
| https public URL | trusted-proxy key present | key absent → problem |
| plain HTTP | honest feature note | — |

## Refresh cadence

When a product ships a release you want recognized, bump its row in
`matrix.tsv` (both `min` stays, `max` moves) and cut a new `check.sh`
release — the release workflow re-embeds the table and re-verifies the
drift gate (`tools/embed-matrix.sh --verify`).

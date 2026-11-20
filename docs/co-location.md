# Co-location — several Neuronection apps on one host

The installer defaults make this the easy path. Each app answers on its
own port, so installing a second app is just… installing it:

| App | Default port | One-liner |
|---|---|---|
| Health Assistant | **8090** | `curl -fsSL https://neuronection.com/install/health.sh \| bash` |
| Study Assistant | **8091** | `curl -fsSL https://neuronection.com/install/study.sh \| bash` |
| Career Assistant | **8092** | `curl -fsSL https://neuronection.com/install/career.sh \| bash` |

Install order doesn't matter. Each app is an independent Compose project
with its own database and volumes. If a foreign service already holds
the port, the installer stops **before** pulling anything and tells you
the exact fix (`--http-port 8095` on that install, or `--auto-ports` to
let it pick a free one).

## Give the host a stable name

The apps validate the browser's `Host` header against the configured
public URL, and health's first-run setup link is built from it. Give the
machine a DHCP reservation (or static hostname) and pass it at install
time so links, cookies and redirects all agree:

```bash
curl -fsSL https://neuronection.com/install/health.sh | bash -s -- -- --app-url http://myserver.lan:8090
```

Same for study/career with `--public-url http://myserver.lan:8091`.

## Same hostname, no cookie fights

Cookies are scoped by **hostname** — ports are ignored by browsers. The
apps use per-app cookie prefixes (`ha_access`, `sa_access`,
`career_access`), so logging into one app never logs you out of another
on the same host. Apps installed before the prefix change expire the
old shared names automatically on the first request after upgrade.

## Remote access

Use a VPN (WireGuard, Tailscale, …). The apps answer plain HTTP on the
LAN; a VPN tunnels it to your devices wherever they are.

## The honest limits of plain HTTP

Without TLS, browsers treat `http://<lan-ip>:<port>` as insecure
context, which disables — by browser policy, not by ours:

- **passkeys** (WebAuthn) — password login still works
- **Web Push notifications** (health's VAPID push)
- Clipboard API (some copy buttons fall back), PWA install

## Adding TLS later lights those features up

Put a reverse proxy in front when you're ready (see
[`byo-proxy.md`](byo-proxy.md)): set the app's public-URL env to
`https://…` and the trusted-proxy count, keep the port. No reinstall —
passkeys and push start working. Expect one re-login at the switch
(cookie names gain the `__Host-` binding when the scheme flips).

## Ports in conflict

Installer pre-flight refuses to start on a busy port and names the fix.
Deliberately moving an app? `--http-port 8095` persists in its `.env`.
Then re-run `check.sh` — it warns (not fails) about non-default ports
and fails only on real collisions or broken health.

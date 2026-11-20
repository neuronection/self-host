# Bring your own reverse proxy

The apps are ordinary HTTP services: an nginx entrypoint per app that
serves the SPA, proxies the API, and speaks to the backend. Put your
existing proxy (nginx, Caddy, Traefik, …) in front, terminate TLS
there, and configure each app so it knows its public origin.

## What your proxy must do

1. **Terminate TLS.** Passkeys (WebAuthn) and Web Push require the
   secure context; plain-HTTP deployments can't use them.
2. **Forward the proxy facts** so the app sees the real client:
   - `Host` — pass the browser's host through unmodified
   - `X-Forwarded-Proto` — `https`
   - `X-Forwarded-For` — append the client IP (don't replace)
3. **Raise the app's trusted-proxy count** to the number of proxies in
   front of the app's nginx — typically **2** (your proxy + the app's
   own nginx). Health's installer writes `HA_TRUSTED_PROXY_COUNT=1`
   by default; the career/study env examples ship `1` as well. Raise
   each app's key to `2` when you front it, or client IPs and
   rate-limit buckets will come from your proxy instead of the user.
4. **Forward WebSocket upgrades** (`Upgrade`/`Connection`) — study and
   health use live streams.
5. **Body size ≥ the app's limit.** Career defaults to 25 MB uploads
   (`CAREER_MAX_UPLOAD_MB`); nginx's default `client_max_body_size 1m`
   will 413 long before the app does.
6. **Exactly one compression owner.** The app's nginx compresses;
   don't enable gzip/brotli for the same responses at your edge, or
   double-compressed responses break clients.
7. **Don't rewrite the app's CSP or security headers** — pass them
   through. The app owns its policy.

## Tell each app its public origin

Set the public URL (per install or later in the app's env file), then
restart the app's stack:

| App | Flag at install | Env key |
|---|---|---|
| Health | `--app-url https://health.example.com` | `APP_URL` |
| Study | `--public-url https://study.example.com` | `SA_PUBLIC_URL` |
| Career | `--public-url https://career.example.com` | `CAREER_PUBLIC_URL` |

The public origin drives cookies (`Secure` + `__Host-` binding under
https), CORS and OAuth redirects. `https://` pins Secure cookies.

If the app binds loopback instead of a LAN interface, add
`--bind 127.0.0.1` at install (or `HTTP_BIND=127.0.0.1` in its env) —
only your proxy can then reach it.

## Health specifics

- Configure the **VAPID keys** (generated at install; see the app docs)
  so Web Push works under https.
- The first-run setup link is printed once by the installer
  (`/setup?token=…`) — it's built from the public URL.

## Verify your setup

```bash
curl -fsSL https://neuronection.com/install/check.sh | bash
```

`check.sh` fails the host when an https public URL is configured
without the trusted-proxy-count key, and confirms health endpoints and
ports otherwise.

## nginx sample (one server block per app)

```nginx
server {
    listen 443 ssl;
    server_name career.example.com;

    ssl_certificate     /etc/letsencrypt/live/career.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/career.example.com/privkey.pem;

    client_max_body_size 32m;          # ≥ the app's upload limit

    location / {
        proxy_pass http://127.0.0.1:8092;   # app bound to loopback
        proxy_set_header Host              $host;
        proxy_set_header X-Forwarded-Proto https;
        proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_http_version 1.1;
        proxy_set_header Upgrade    $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_read_timeout 300s;
    }
}
```

## Caddy sample

```caddyfile
career.example.com {
    reverse_proxy 127.0.0.1:8092 {
        header_up Host {host}
        header_up X-Forwarded-Proto https
        header_up X-Forwarded-For {remote_host}
    }
    request_body {
        max_size 32MB
    }
}
```

Caddy terminates TLS (automatic certificates), forwards the upgrade
headers for WebSockets by default, and does not compress upstream
responses it proxies — matching the single-compressor rule.

## One re-login, then features light up

Flipping an app from plain HTTP to https swaps its cookies to the
`__Host-` bound names — expect one re-login. After that: passkeys,
Web Push, clipboard and PWA install all work, and `check.sh` goes
green with the proxy keys in place.

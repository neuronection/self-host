<!-- NEURONECTION:HEADER:START -->
<div align="center">

# Self-hosting Neuronection

Run Career, Study and Health Assistant on your own host.

[![License](https://img.shields.io/badge/license-Apache--2.0-green.svg)](LICENSE)

**[Documentation](#documentation)**

Part of the <a href="https://neuronection.com/"><picture><source media="(prefers-color-scheme: dark)" srcset="https://neuronection.com/logos/neuronection-dark.png?v=4"><img src="https://neuronection.com/logos/neuronection.png?v=4" height="22" align="middle" alt=""></picture>&nbsp;<picture><source media="(prefers-color-scheme: dark)" srcset="https://neuronection.com/logos/neuronection-wordmark-dark.png?v=4"><img src="https://neuronection.com/logos/neuronection-wordmark.png?v=4" height="14" align="middle" alt="Neuronection"></picture></a> family

</div>
<!-- NEURONECTION:HEADER:END -->

Pick the tier that matches your machine: simple self-hosting on a home LAN (plain HTTP per port, VPN for remote access), power self-hosting behind your own reverse proxy with TLS, or the desktop apps from neuronection.com. This repository covers the first two paths.

## Requirements

- A Linux host you control, with `bash` 4+, `curl`, `tar`, `python3` and `sha256sum` or `shasum`.
- Docker with Compose v2 and a non-root account that can run Docker.
- Free ports for the apps you install: Health `8090`, Study `8091`, Career `8092` by default.
- `check.sh` needs `bash`, `docker`, `python3` and `curl`.

## Quick start

Download one release bootstrap, inspect it, then run it. The three apps use their own default ports, so they can share a host without flags; start with Health Assistant:

```bash
curl -fL https://neuronection.com/install/health.sh -o health-bootstrap.sh
less health-bootstrap.sh
bash health-bootstrap.sh
```

The installer verifies the release bundle, generates `~/health-assistant/.env` and starts the stack on the loopback interface. Open `http://127.0.0.1:8090`, check `/health` and `/ready`, and create the first account or complete the setup token flow it prints. For Study (`study.sh`, port `8091`) and Career (`career.sh`, port `8092`) follow the same three steps using the matching file name. See the product guides for each app's exact prerequisites.

To undo the Health install safely, stop and remove its containers while keeping data:

```bash
bash ~/health-assistant/scripts/uninstall.sh
```

`--purge` also removes that app's named volumes after showing what will be deleted and asking for confirmation.

## Is my host set up right?

Download and inspect the read-only verifier, then run it:

```bash
curl -fL https://neuronection.com/install/check.sh -o check.sh
less check.sh
bash check.sh
```

`check.sh` compares ports, health endpoints, installed versions and proxy posture against the compatibility matrix, never changes anything, and exits `2` when something is misaligned.

## Operating an install

Every app ships its own lifecycle scripts in the install directory:

```bash
bash scripts/backup.sh          # per-app backup
bash scripts/update.sh          # update (extract new bundle first)
bash scripts/uninstall.sh       # remove containers; keeps your data
bash scripts/uninstall.sh --purge   # …and delete this app's volumes (asks)
```

<!-- NEURONECTION:DOCUMENTATION:START -->
## Documentation

| Task | Guides |
| --- | --- |
| Choose and run | [Co-location](docs/co-location.md) · [Reverse proxy](docs/byo-proxy.md) · [Compatibility](docs/compatibility.md) · [Moving an instance](docs/migration.md) |
<!-- NEURONECTION:DOCUMENTATION:END -->

<!-- NEURONECTION:SECURITY:START -->
## Security

[Security guidance](docs/byo-proxy.md)
<!-- NEURONECTION:SECURITY:END -->

Review the reverse-proxy and TLS guidance before exposing an app beyond loopback. Each product owns its installation and recovery guide.

## Repository layout

```text
check.sh            read-only alignment verifier (self-contained)
matrix.tsv          the compatibility matrix (generated in dev, embedded in check.sh)
docs/               co-location, byo-proxy, compatibility, migration
tests/run.sh        the check.sh wall: 21 cases, fake docker + fake curl
```

<!-- NEURONECTION:LICENSE:START -->
## License

[Apache License 2.0](LICENSE)
<!-- NEURONECTION:LICENSE:END -->

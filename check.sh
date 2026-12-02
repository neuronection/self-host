#!/usr/bin/env bash
#
# neuronection/self-host — check.sh: read-only alignment verifier.
#
# Inspects the Neuronection apps on this machine and reports whether the
# host is aligned with the family defaults. It NEVER writes, restarts or
# fixes anything: read it, then run it.
#
# Checks (per installed app):
#   · which family apps exist (compose project discovery) and run
#   · published host port vs the family default (8090/8091/8092) + collisions
#   · the app's health endpoint answers on localhost
#   · installed version vs the embedded compatibility matrix
#       - below the minimum known-good  → problem (named upgrade path)
#       - newer than this matrix knows  → warning only (products release
#         independently of this repo)
#   · https public URL without the app's trusted-proxy-count key → problem
#   · plain-HTTP deployments get an honest note about HTTPS-tier features
#   · a pre-upgrade host still on docker/.env is read as a legacy fallback
#     for career/study and noted (migration warning only, never a failure);
#     health never used the legacy path, so it is never read there
#
# Product env files are read ONLY for key presence; secret-shaped values
# never enter the output (PASSWORD/TOKEN/SECRET/KEY is redacted in every
# form, including --json).
#
# Requirements: bash, docker (compose v2 labels), python3, curl.
#
# Usage:
#   check.sh                    # human report; exit 0 aligned, 2 misaligned
#   check.sh --json             # machine-readable report (CI/scripts)
#   check.sh --home PATH        # discovery root for install dirs (default ~)
#   check.sh --help             # this help
#   check.sh --version          # script + matrix revision
#
# Exit codes:  0 aligned · 1 usage/prerequisite · 2 misaligned (named issues)
#
#     SPDX-License-Identifier: Apache-2.0

set -u

CHECK_VER="0.1.0"
MATRIX_REV="2026-11-20"

print_help() {
    sed -n '3,/^[^#]/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
    exit 0
}

die() { echo "check.sh: $*" >&2; exit 1; }

JSON=0 HOME_ROOT="${HOME}"
while [ "$#" -gt 0 ]; do
    case "$1" in
        --json) JSON=1 ;;
        --home) [ "$#" -ge 2 ] || die "--home needs a value"; HOME_ROOT="$2"; shift ;;
        --help|-h) print_help ;;
        --version) echo "check.sh $CHECK_VER (matrix $MATRIX_REV)"; exit 0 ;;
        *) die "unknown flag: $1 (see --help)" ;;
    esac
    shift
done

command -v docker >/dev/null 2>&1 || die "docker not found on PATH (exit 1)"
command -v python3 >/dev/null 2>&1 || die "python3 not found on PATH (exit 1)"
command -v curl >/dev/null 2>&1 || die "curl not found on PATH (exit 1)"
docker info >/dev/null 2>&1 || die "docker is not reachable (daemon down or no permission) — nothing checked"

# ── embedded compatibility matrix (generated from matrix.tsv) ──────────────
# BEGIN MATRIX (generated from matrix.tsv — do not hand-edit this block)
MATRIX='career	career-assistant	career-assistant	.env	/health	8092	0.18.3	0.18.3	CAREER_TRUSTED_PROXY_COUNT	CAREER_PUBLIC_URL
study	study-assistant	study-assistant	.env	/api/v1/health	8091	0.14.3	0.14.3	SA_TRUSTED_PROXY_COUNT	SA_PUBLIC_URL
health	health-assistant	health-assistant	.env	/health	8090	0.11.2	0.11.2	HA_TRUSTED_PROXY_COUNT	APP_URL'
# END MATRIX

# ── stage 1: resolve facts per app (bash + docker + curl) ──────────────────
# Resolved columns (TSV): app installed running host_port version
#                         health_code public_url proxy_present
#                         expected_port min_version max_known proxy_key
FACTS_FILE="$(mktemp)"
OUT_FILE="$(mktemp)"
trap 'rm -f "$FACTS_FILE" "$OUT_FILE"' EXIT

printf '%s\n' "$MATRIX" | while IFS=$'\t' read -r APP PROJECT DIR ENV_FILE HEALTH_PATH DEF_PORT MIN_VERSION MAX_KNOWN PROXY_KEY PUBKEY_KEY; do
    case "$APP" in ''|\#*) continue ;; esac
    DIR_PATH="$HOME_ROOT/$DIR"

    RUNNING=0 STOPPED=0 HOST_PORT=""
    while IFS=$'\t' read -r STATUS PORTSPEC; do
        [ -n "$STATUS" ] || continue
        case "$STATUS" in *Up*) RUNNING=1 ;; *) STOPPED=1 ;; esac
        if [ -z "$HOST_PORT" ]; then
            HOST_PORT="$(printf '%s' "$PORTSPEC" | sed -nE 's/.*:([0-9]+)->80\/tcp.*/\1/p')"
        fi
    done < <(docker ps -a --filter "label=com.docker.compose.project=$PROJECT" --format '{{.Status}}\t{{.Ports}}' 2>/dev/null || true)
    INSTALLED=$((RUNNING + STOPPED))

    ROW_VER=""
    if [ -f "$DIR_PATH/manifest.json" ]; then
        ROW_VER="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("version",""))' "$DIR_PATH/manifest.json" 2>/dev/null || true)"
    fi

    HEALTH_CODE=""
    if [ "$RUNNING" -eq 1 ] && [ -n "$HOST_PORT" ]; then
        HEALTH_CODE="$(curl -m 5 -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:${HOST_PORT}${HEALTH_PATH}" 2>/dev/null || true)"
    fi

    ENV_PATH="$DIR_PATH/$ENV_FILE"
    LEGACY_ENV=0
    if [ ! -f "$ENV_PATH" ] && [ "$APP" != "health" ] && [ "$ENV_FILE" = ".env" ] \
        && [ -f "$DIR_PATH/docker/.env" ]; then
        ENV_PATH="$DIR_PATH/docker/.env"
        LEGACY_ENV=1
    fi

    PUBLIC_URL="" PROXY_PRESENT=0
    if [ -f "$ENV_PATH" ]; then
        PROXY_PRESENT="$(python3 -c 'import sys; print(1 if any(l.split("=",1)[0].strip()==sys.argv[1] for l in open(sys.argv[2],encoding="utf-8",errors="replace")) else 0)' "$PROXY_KEY" "$ENV_PATH" 2>/dev/null || echo 0)"
        PUBLIC_URL="$(python3 -c 'import sys
for l in open(sys.argv[1], encoding="utf-8", errors="replace"):
    k, _, v = l.strip().partition("=")
    if k.strip() == sys.argv[2]:
        print(v.strip()); break' "$ENV_PATH" "$PUBKEY_KEY" 2>/dev/null || true)"
    fi

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$APP" "$INSTALLED" "$RUNNING" "$HOST_PORT" "$ROW_VER" "$HEALTH_CODE" \
        "$PUBLIC_URL" "$PROXY_PRESENT" "$DEF_PORT" "$MIN_VERSION" "$MAX_KNOWN" "$PROXY_KEY" "$LEGACY_ENV"
done > "$FACTS_FILE"

# ── stage 2: compare, report, decide (python) ──────────────────────────────
export CHECK_JSON="$JSON" CHECK_VERSION="$CHECK_VER" CHECK_MATRIX_REV="$MATRIX_REV"
python3 - "$FACTS_FILE" > "$OUT_FILE" <<'PYREPORT'
import json, os, re, sys

json_mode = os.environ.get("CHECK_JSON") == "1"
version, matrix_rev = os.environ["CHECK_VERSION"], os.environ["CHECK_MATRIX_REV"]

RED = re.compile(r"(?im)^([^=\n]*(?:PASSWORD|TOKEN|SECRET|KEY)[^=\n]*)=.*$")

def redact(text: str) -> str:
    return RED.sub(lambda m: m.group(1) + "=[REDACTED]", text)

SECRET_KEY = re.compile(r"(?i)(password|token|secret|key)")

def redact_obj(obj):
    if isinstance(obj, dict):
        out = {}
        for k, v in obj.items():
            # Only secret-valued string fields are redacted. Structural
            # booleans (trustedProxyKeyPresent, publicUrlKeyPresent) keep
            # their real value so --json consumers can tell presence from
            # absence.
            if isinstance(v, str) and SECRET_KEY.search(k):
                out[k] = "[REDACTED]"
            else:
                out[k] = redact_obj(v)
        return out
    if isinstance(obj, list):
        return [redact_obj(v) for v in obj]
    if isinstance(obj, str):
        return redact(obj)
    return obj

def ver_tuple(v):
    nums = re.findall(r"\d+", v or "")
    return tuple(int(x) for x in nums[:3]) if len(nums) >= 2 else None

issues, warnings, notes, apps, port_owner = [], [], [], [], {}

with open(sys.argv[1], encoding="utf-8") as fh:
    for line in fh:
        cols = line.rstrip("\n").split("\t")
        if len(cols) != 13:
            continue
        app, installed, running, host_port, ver, health_code, purl, proxy_present, \
            expected_port, min_version, max_known, proxy_key, legacy_env = cols
        vt, min_t, max_t = ver_tuple(ver), ver_tuple(min_version), ver_tuple(max_known)
        row = {
            "app": app,
            "installed": installed == "1",
            "running": running == "1",
            "hostPort": host_port or None,
            "expectedPort": expected_port,
            "version": ver or None,
            "healthOk": (health_code == "200") if running == "1" else None,
            "publicUrl": purl or None,
            "trustedProxyKeyPresent": proxy_present == "1",
            "minVersion": min_version,
            "maxKnown": max_known,
            "newerThanMatrix": bool(max_t and vt and vt > max_t),
        }
        apps.append(row)

        if legacy_env == "1":
            notes.append(f"{app}: using legacy docker/.env — the next --upgrade migrates it to .env")

        if not row["installed"]:
            notes.append(f"{app}: not installed (nothing to check)")
            continue
        if not row["running"]:
            notes.append(f"{app}: stack present but stopped — start it to check health")

        if row["hostPort"]:
            if row["hostPort"] in port_owner:
                issues.append(f"port collision: {app} and {port_owner[row['hostPort']]} "
                              f"both publish host port {row['hostPort']}")
            else:
                port_owner[row["hostPort"]] = app
            if row["hostPort"] != row["expectedPort"]:
                notes.append(f"{app}: publishes {row['hostPort']} (family default {row['expectedPort']} — "
                             "fine if intentional; the table lives in docs/co-location.md)")

        if row["running"] and row["healthOk"] is not True:
            issues.append(f"{app}: health endpoint did not answer 200 on 127.0.0.1:{row['hostPort']}")

        if row["installed"] and not vt:
            warnings.append(f"{app}: installed version unknown (no manifest.json) — matrix check skipped")
        elif vt and vt < min_t:
            issues.append(f"{app}: version {ver} predates the per-app cookie fix (needs ≥ {min_version}) — "
                          "co-located apps would share cookie names and log each other out. Update: "
                          "extract the new release bundle over the install dir, then scripts/update.sh.")
        elif max_t and vt > max_t:
            warnings.append(f"{app}: version {ver} is newer than this matrix knows ({max_known}) — "
                            "assuming fine; refresh check.sh when convenient")

        if purl.startswith("https://") and not row["trustedProxyKeyPresent"]:
            issues.append(f"{app}: public URL is https but {proxy_key} is not set — set it to the number "
                          "of trusted proxy hops (your proxy + the app's own nginx = 2)")
        if row["running"] and not purl.startswith("https://"):
            notes.append(f"{app}: plain HTTP — password login works on the LAN/VPN, but passkeys, Web Push, "
                         "the Clipboard API and PWA install require HTTPS (docs/byo-proxy.md)")

report = {
    "check": "neuronection self-host alignment",
    "checkShVersion": version,
    "matrixRev": matrix_rev,
    "aligned": not issues,
    "issues": issues,
    "warnings": warnings,
    "notes": notes,
    "apps": redact_obj(apps),
}

if json_mode:
    print(json.dumps(redact_obj(report), indent=2))
else:
    print(report["check"])
    print("-" * len(report["check"]))
    for row in apps:
        if not row["installed"]:
            print(f"  {row['app']:<8} not installed")
            continue
        state = "running" if row["running"] else "stopped"
        health = "health ok" if row["healthOk"] else ("HEALTH FAILING" if row["running"] else "-")
        ver = row["version"] or "unknown"
        flag = " [newer than matrix]" if row["newerThanMatrix"] else ""
        print(f"  {row['app']:<8} {state:<8} port {row['hostPort'] or '-':<6} {ver:<10} {health}{flag}")
    for label, items, mark in (("ISSUES", issues, "!"), ("warnings", warnings, "~"), ("notes", notes, "-")):
        if items:
            print(f"\n{label}:")
            for item in items:
                print(f"  {mark} {item}")
    print()
    print("Aligned." if not issues else "Not aligned — see ISSUES above.")

sys.exit(0 if not issues else 2)
PYREPORT

STATUS=$?
cat "$OUT_FILE"
exit "$STATUS"

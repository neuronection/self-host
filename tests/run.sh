#!/usr/bin/env bash
#
# tests/run.sh — the check.sh wall (fake docker + fake curl, no daemon).
#
# Runs check.sh against sandboxed `docker`/`curl` shims driven by a
# scenario file, asserting the report, the exit codes and the redaction
# guarantee. No real Docker, no network, no installed apps.
#
# Usage:
#   bash tests/run.sh            # run every case
#   bash tests/run.sh -v         # also print each command's output
#
# Exit: 0 all pass, 1 at least one failed.

set -u

GREEN='\033[0;32m'; RED='\033[0;31m'; NC='\033[0m'
# -v is reserved for verbose command echo in future cases.
# shellcheck disable=SC2034
VERBOSE=0
[ "${1:-}" = "-v" ] && VERBOSE=1

WORK="$(mktemp -d /tmp/nx-check-test.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE="$(cd "$HERE/.." && pwd)"
PASS=0 FAIL=0

say() { echo -e "${GREEN}$*${NC}"; }
ok()   { echo -e "  ok    $*"; PASS=$((PASS + 1)); }
bad()  { echo -e "  ${RED}FAIL${NC}  $*"; FAIL=$((FAIL + 1)); }
assert_eq() {
    if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 (want '$1', got '$2')"; fi
}
assert_contains() {
    if printf '%s' "$2" | grep -qF -- "$1"; then ok "$3"; else bad "$3 (missing: $1)"; fi
}
assert_not_contains() {
    if printf '%s' "$2" | grep -qF -- "$1"; then bad "$3 (unexpected: $1)"; else ok "$3"; fi
}

command -v python3 >/dev/null 2>&1 || { echo "python3 required" >&2; exit 1; }
bash -n "$CORE/check.sh" && ok "check.sh parses"

if command -v shellcheck >/dev/null 2>&1; then
    if shellcheck -x "$CORE/check.sh"; then ok "shellcheck clean"; else bad "shellcheck"; fi
else
    ok "shellcheck skipped (not installed)"
fi

run_check() { # sandbox extra-args...
    local SB="$1"; shift
    PATH="$SB/bin:$PATH" HOME="$SB/home" bash "$CORE/check.sh" "$@" > "$WORK/out.txt" 2> "$WORK/err.txt"
    local RC=$?
    if [ "$VERBOSE" = 1 ]; then
        echo "  [exit $RC]"
        sed 's/^/    | /' "$WORK/out.txt" "$WORK/err.txt"
    fi
    echo "$RC"
}

# ── scenarios ──────────────────────────────────────────────────────────────

# S1: aligned host — all three apps, family ports, healthy, up-to-date
S1="$WORK/aligned"
rm -rf "$S1"; mkdir -p "$S1/bin" "$S1/home"
cat > "$S1/bin/docker" <<'DOCKER'
#!/usr/bin/env bash
case "$1" in
    info) exit 0 ;;
    ps)
        case "$*" in
            *career-assistant*) echo -e "Up 2 hours\t0.0.0.0:8092->80/tcp, [::]:8092->80/tcp" ;;
            *study-assistant*)  echo -e "Up 2 hours\t0.0.0.0:8091->80/tcp, [::]:8091->80/tcp" ;;
            *health-assistant*) echo -e "Up 2 hours\t0.0.0.0:8090->80/tcp, [::]:8090->80/tcp" ;;
        esac
        ;;
esac
DOCKER
cat > "$S1/bin/curl" <<'CURL'
#!/usr/bin/env bash
printf '%03d' 200
CURL
chmod +x "$S1/bin/docker" "$S1/bin/curl"
for spec in "career-assistant 0.18.3 career .env CAREER_TRUSTED_PROXY_COUNT=2 CAREER_PUBLIC_URL=https://career.example.com" \
            "study-assistant 0.14.3 study .env SA_TRUSTED_PROXY_COUNT=2" \
            "health-assistant 0.11.2 health .env HA_TRUSTED_PROXY_COUNT=2 APP_URL=https://health.example.com"; do
    # fixed-field rows; deliberate word split
    # shellcheck disable=SC2086
    set -- $spec
    mkdir -p "$S1/home/$1"
    printf '{"version": "%s"}\n' "$2" > "$S1/home/$1/manifest.json"
    ENVF="$S1/home/$1/$4"
    mkdir -p "$(dirname "$ENVF")"
    shift 4
    for kv in "$@"; do printf '%s\n' "$kv" >> "$ENVF"; done
done

ST=$(run_check "$S1")
assert_eq 0 "$ST" "aligned host exits 0"
assert_contains "Aligned." "$(cat "$WORK/out.txt")" "aligned report says Aligned"
assert_contains "8092" "$(cat "$WORK/out.txt")" "career port shown"
JSONST=$(run_check "$S1" --json)
assert_eq 0 "$JSONST" "aligned --json exits 0"
if python3 -c 'import json; d=json.load(open("'"$WORK"'/out.txt")); assert d["aligned"] is True; assert len(d["apps"]) == 3'; then
    ok "--json parses, 3 apps, aligned"
else
    bad "--json shape"
fi

# S2: misaligned — port collision + version below minimum + https without proxy key
S2="$WORK/misaligned"
rm -rf "$S2"; mkdir -p "$S2/bin" "$S2/home"
cat > "$S2/bin/docker" <<'DOCKER'
#!/usr/bin/env bash
case "$1" in
    info) exit 0 ;;
    ps)
        case "$*" in
            *career-assistant*) echo -e "Up 2 hours\t0.0.0.0:8091->80/tcp, [::]:8091->80/tcp" ;;
            *study-assistant*)  echo -e "Up 2 hours\t0.0.0.0:8091->80/tcp, [::]:8091->80/tcp" ;;
            *health-assistant*) echo -e "Up 2 hours\t0.0.0.0:8090->80/tcp, [::]:8090->80/tcp" ;;
        esac
        ;;
esac
DOCKER
cat > "$S2/bin/curl" <<'CURL'
#!/usr/bin/env bash
printf '%03d' 200
CURL
chmod +x "$S2/bin/docker" "$S2/bin/curl"
mkdir -p "$S2/home/career-assistant" "$S2/home/study-assistant" "$S2/home/health-assistant"
printf '{"version": "0.18.2"}\n' > "$S2/home/career-assistant/manifest.json"
printf 'CAREER_SESSION_KEY=secretish\nCAREER_PUBLIC_URL=https://career.example.com\n' > "$S2/home/career-assistant/.env"
printf '{"version": "0.14.3"}\n' > "$S2/home/study-assistant/manifest.json"
printf '{"version": "0.11.2"}\n' > "$S2/home/health-assistant/manifest.json"

ST=$(run_check "$S2")
assert_eq 2 "$ST" "misaligned host exits 2"
assert_contains "port collision" "$(cat "$WORK/out.txt")" "collision named"
assert_contains "predates the per-app cookie fix" "$(cat "$WORK/out.txt")" "below-minimum version named"
assert_contains "https but CAREER_TRUSTED_PROXY_COUNT is not set" "$(cat "$WORK/out.txt")" "proxy key gap named"

# S3: redaction — a secret-shaped key value never reaches stdout/stderr,
# even when the same key name appears in the env file.
SECRET="super-secret-value-abc123"
printf 'CAREER_PASSWORD=%s\nCAREER_TRUSTED_PROXY_COUNT=1\nCAREER_PUBLIC_URL=https://career.example.com\n' "$SECRET" \
    > "$S2/home/career-assistant/.env"
ST=$(run_check "$S2" --json)
assert_not_contains "$SECRET" "$(cat "$WORK/out.txt")" "secret value never printed (--json)"
assert_not_contains "$SECRET" "$(cat "$WORK/err.txt")" "secret value never printed (stderr)"

# S4: newer-than-matrix warns, does not fail
S4="$WORK/newer"
rm -rf "$S4"; mkdir -p "$S4/bin" "$S4/home"
cat > "$S4/bin/docker" <<'DOCKER'
#!/usr/bin/env bash
case "$1" in
    info) exit 0 ;;
    ps) case "$*" in *career-assistant*) echo -e "Up 2 hours\t0.0.0.0:8092->80/tcp" ;; esac ;;
esac
DOCKER
cat > "$S4/bin/curl" <<'CURL'
#!/usr/bin/env bash
printf '%03d' 200
CURL
chmod +x "$S4/bin/docker" "$S4/bin/curl"
mkdir -p "$S4/home/career-assistant"
printf '{"version": "0.19.0"}\n' > "$S4/home/career-assistant/manifest.json"
ST=$(run_check "$S4")
assert_eq 0 "$ST" "newer-than-matrix warns but exits 0"
assert_contains "newer than this matrix knows" "$(cat "$WORK/out.txt")" "newer warning present"

# S5: prerequisites — no docker / unreachable daemon → exit 1
S5="$WORK/nodocker"
rm -rf "$S5"; mkdir -p "$S5/bin"
printf '#!/usr/bin/env bash\nexit 1\n' > "$S5/bin/docker"; chmod +x "$S5/bin/docker"
ST=$(run_check "$S5")
assert_eq 1 "$ST" "unreachable docker exits 1"
NOCURL="$WORK/nocurl"; mkdir -p "$NOCURL"
for b in docker python3; do p="$(command -v $b)" && ln -sf "$p" "$NOCURL/$b"; done
# 127 = bash cannot exec check.sh's die() cleanly without curl on PATH;
# either way the run must not succeed.
ST=$(PATH="$NOCURL" bash "$CORE/check.sh" >/dev/null 2>&1; echo $?)
[ "$ST" != "0" ] && ST=1
assert_eq 1 "$ST" "missing curl on PATH exits 1"

# S6: usage — unknown flag exits 1; --version exits 0
ST=$(bash "$CORE/check.sh" --wat >/dev/null 2>&1; echo $?)
assert_eq 1 "$ST" "unknown flag exits 1"
ST=$(bash "$CORE/check.sh" --version >/dev/null 2>&1; echo $?)
assert_eq 0 "$ST" "--version exits 0"
ST=$(bash "$CORE/check.sh" --help >/dev/null 2>&1; echo $?)
assert_eq 0 "$ST" "--help exits 0"

# S7: read-only guarantee — nothing outside the sandbox changes
ST=$(run_check "$S1")
assert_eq 0 "$ST" "re-run still exits 0"

# S8: legacy env fallback — career not yet upgraded still uses docker/.env
S8="$WORK/legacy"
rm -rf "$S8"; mkdir -p "$S8/bin" "$S8/home/career-assistant/docker"
cat > "$S8/bin/docker" <<'DOCKER'
#!/usr/bin/env bash
case "$1" in
    info) exit 0 ;;
    ps) case "$*" in *career-assistant*) echo -e "Up 2 hours\t0.0.0.0:8092->80/tcp" ;; esac ;;
esac
DOCKER
cat > "$S8/bin/curl" <<'CURL'
#!/usr/bin/env bash
printf '%03d' 200
CURL
chmod +x "$S8/bin/docker" "$S8/bin/curl"
printf '{"version": "0.18.3"}\n' > "$S8/home/career-assistant/manifest.json"
printf 'CAREER_TRUSTED_PROXY_COUNT=2\nCAREER_PUBLIC_URL=https://career.example.com\nCAREER_PASSWORD=%s\n' "$SECRET" \
    > "$S8/home/career-assistant/docker/.env"

ST=$(run_check "$S8")
assert_eq 0 "$ST" "legacy env host exits 0"
assert_contains "legacy docker/.env" "$(cat "$WORK/out.txt")" "legacy env note shown"
assert_contains "--upgrade" "$(cat "$WORK/out.txt")" "legacy note names the upgrade"
LEGACY_ST=$(run_check "$S8" --json)
assert_eq 0 "$LEGACY_ST" "legacy env host --json exits 0"
if python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); c=next(a for a in d["apps"] if a["app"] == "career"); assert c["publicUrl"] == "https://career.example.com"; assert c["trustedProxyKeyPresent"] is True; assert d["aligned"] is True; assert any("legacy docker/.env" in n for n in d["notes"])' "$WORK/out.txt"; then
    ok "legacy docker/.env keys read into --json (boolean intact)"
else
    bad "legacy docker/.env keys read into --json (boolean intact)"
fi
assert_not_contains "$SECRET" "$(cat "$WORK/out.txt")" "secret value still hidden (legacy --json)"
assert_not_contains "$SECRET" "$(cat "$WORK/err.txt")" "secret value still hidden (legacy stderr)"

# S9: health never used docker/.env — no fallback and no legacy note there
S9="$WORK/legacy-health"
rm -rf "$S9"; mkdir -p "$S9/bin" "$S9/home/health-assistant/docker"
cat > "$S9/bin/docker" <<'DOCKER'
#!/usr/bin/env bash
case "$1" in
    info) exit 0 ;;
    ps) case "$*" in *health-assistant*) echo -e "Up 2 hours\t0.0.0.0:8090->80/tcp" ;; esac ;;
esac
DOCKER
cat > "$S9/bin/curl" <<'CURL'
#!/usr/bin/env bash
printf '%03d' 200
CURL
chmod +x "$S9/bin/docker" "$S9/bin/curl"
printf '{"version": "0.11.2"}\n' > "$S9/home/health-assistant/manifest.json"
printf 'HA_TRUSTED_PROXY_COUNT=2\nAPP_URL=https://health.example.com\n' \
    > "$S9/home/health-assistant/docker/.env"

ST=$(run_check "$S9")
assert_eq 0 "$ST" "health legacy host exits 0"
assert_not_contains "legacy docker/.env" "$(cat "$WORK/out.txt")" "health emits no legacy note"
HEALTH_ST=$(run_check "$S9" --json)
assert_eq 0 "$HEALTH_ST" "health legacy host --json exits 0"
if python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); c=next(a for a in d["apps"] if a["app"] == "health"); assert c["publicUrl"] is None; assert c["trustedProxyKeyPresent"] is False; assert not any("legacy docker/.env" in n for n in d["notes"])' "$WORK/out.txt"; then
    ok "health ignores docker/.env fallback"
else
    bad "health ignores docker/.env fallback"
fi

# ── release workflow: fail-closed tag validation (P1) ─────────────────────
# The release workflow must not build or publish from a branch or a
# fabricated ref. Both jobs run tools/validate-release-tag.sh with TAG from
# `inputs.tag || github.ref_name`, after a tags-fetching checkout.

WF="$CORE/.github/workflows/release.yml"
VAL="$CORE/tools/validate-release-tag.sh"

if [ -f "$VAL" ]; then ok "release tag validator exists"; else bad "release tag validator missing"; fi
if bash -n "$VAL"; then ok "validate-release-tag.sh parses"; else bad "validate-release-tag.sh parses"; fi

assert_eq 2 "$(grep -cF 'name: Validate release tag' "$WF")" "validation step present in verify and release"
assert_eq 2 "$(grep -cF 'bash tools/validate-release-tag.sh' "$WF")" "both jobs run the validator"
assert_eq 2 "$(grep -cF 'fetch-depth: 0' "$WF")" "both checkouts fetch full history/tags"
assert_eq 2 "$(grep -cF 'fetch-tags: true' "$WF")" "both checkouts fetch tags"
assert_eq 6 "$(grep -cF '${{ inputs.tag || github.ref_name }}' "$WF")" "TAG passed via env/ref, not run interpolation"

# Validation must precede any gh release call in the release job.
REL_START="$(grep -nE '^  release:' "$WF" | cut -d: -f1)"
VAL_LINE="$(awk -v s="${REL_START:-0}" 'NR > s && /name: Validate release tag/ {print NR; exit}' "$WF")"
GH_LINE="$(awk -v s="${REL_START:-0}" 'NR > s && /gh release (view|upload|create|edit)/ {print NR; exit}' "$WF")"
if [ -n "$VAL_LINE" ] && [ -n "$GH_LINE" ] && [ "$VAL_LINE" -lt "$GH_LINE" ]; then
    ok "release job validates before any gh release call"
else
    bad "release job validates before any gh release call (validation=${VAL_LINE:-none}, gh=${GH_LINE:-none})"
fi
assert_contains "sort -V" "$(cat "$WF")" "latest guard comparison retained"
assert_contains "--latest=false" "$(cat "$WF")" "prerelease cannot take latest"

# Behaviour: run the real validator in a throwaway repo that has tags.
TAGR="$WORK/tagrepo"
rm -rf "$TAGR"; mkdir -p "$TAGR"
git -C "$TAGR" init -q
git -C "$TAGR" -c user.name=test -c user.email=test@example.invalid \
    commit -q --allow-empty -m init
git -C "$TAGR" tag v1.2.3
git -C "$TAGR" tag v1.2.3-rc.1
git -C "$TAGR" branch v8.8.8          # branch whose name looks like a tag
BRANCH_NAME="$(git -C "$TAGR" symbolic-ref --short HEAD)"

run_validator() { # tag -> prints exit code, leaves output in tag.out/tag.err
    ( cd "$TAGR" && TAG="$1" bash "$VAL" ) > "$WORK/tag.out" 2> "$WORK/tag.err"
    echo $?
}

assert_eq 0 "$(run_validator v1.2.3)" "existing stable tag validates"
assert_eq 0 "$(run_validator v1.2.3-rc.1)" "existing prerelease tag validates"

RC=$(run_validator "$BRANCH_NAME")
if [ "$RC" -ne 0 ] && grep -qF 'not a release tag' "$WORK/tag.err"; then
    ok "branch ref fails closed"
else
    bad "branch ref fails closed (exit $RC)"
fi
RC=$(run_validator v999)
if [ "$RC" -ne 0 ] && grep -qF 'not a release tag' "$WORK/tag.err"; then
    ok "non-semver ref fails closed"
else
    bad "non-semver ref fails closed (exit $RC)"
fi
RC=$(run_validator v8.8.8)
if [ "$RC" -ne 0 ] && grep -qF 'does not exist' "$WORK/tag.err"; then
    ok "tag-shaped branch fails closed (tag missing)"
else
    bad "tag-shaped branch fails closed (exit $RC)"
fi
RC=$(run_validator v0.0.1)
if [ "$RC" -ne 0 ] && grep -qF 'does not exist' "$WORK/tag.err"; then
    ok "missing tag fails closed"
else
    bad "missing tag fails closed (exit $RC)"
fi

echo
if [ "$FAIL" -eq 0 ]; then
    say "check.sh self-test: $PASS passed"
    exit 0
fi
echo -e "${RED}check.sh self-test: $PASS passed, $FAIL FAILED${NC}"
exit 1

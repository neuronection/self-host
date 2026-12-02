#!/usr/bin/env bash
#
# tools/embed-matrix.sh — keep check.sh's inline matrix equal to matrix.tsv.
#
# check.sh embeds the compatibility matrix between two marker lines. This
# tool renders that block from matrix.tsv (--render rewrites check.sh in
# place) and verifies equality (--verify, used by CI and the release
# workflow so the repo can never publish a stale matrix).
#
# Usage:
#   tools/embed-matrix.sh --verify          # or --check (alias)
#   tools/embed-matrix.sh --render

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$HERE/../check.sh"
TSV="$HERE/../matrix.tsv"

BEGIN="# BEGIN MATRIX (generated from matrix.tsv — do not hand-edit this block)"
END="# END MATRIX"

render_block() {
    local body
    body="$(grep -vE '^\s*#|^\s*$' "$TSV")"
    printf '%s\nMATRIX=%s\n%s\n' "$BEGIN" "'$body'" "$END"
}

current_block() {
    sed -n "/^${BEGIN//\//\\/}\$/,/^${END//\//\\/}\$/p" "$CHECK"
}

case "${1:-}" in
    --verify|--check)
        if [ "$(current_block)" = "$(render_block)" ]; then
            echo "matrix: check.sh embed matches matrix.tsv"
        else
            echo "matrix: check.sh embed DIFFERS from matrix.tsv" >&2
            echo "run: tools/embed-matrix.sh --render" >&2
            exit 1
        fi
        ;;
    --render)
        python3 - "$CHECK" "$TSV" <<'PY'
import sys

check_path, tsv_path = sys.argv[1], sys.argv[2]
s = open(check_path, encoding="utf-8").read()
rows = [l for l in open(tsv_path, encoding="utf-8").read().splitlines()
        if l.strip() and not l.lstrip().startswith("#")]
block = ("# BEGIN MATRIX (generated from matrix.tsv — do not hand-edit this block)\n"
         "MATRIX='" + "\n".join(rows) + "'\n"
         "# END MATRIX")
start = s.index("# BEGIN MATRIX")
end = s.index("# END MATRIX") + len("# END MATRIX")
open(check_path, "w", encoding="utf-8").write(s[:start] + block + s[end:])
print("matrix: check.sh re-embedded from matrix.tsv")
PY
        ;;
    *)
        echo "usage: tools/embed-matrix.sh --verify|--check | --render" >&2
        exit 1
        ;;
esac

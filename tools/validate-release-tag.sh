#!/usr/bin/env bash
#
# tools/validate-release-tag.sh — fail closed unless $TAG is a semver tag
# that actually exists in the checkout.
#
# The release workflow calls this in both the verify and release jobs with
# TAG from `inputs.tag || github.ref_name`, so a branch (or a fabricated
# ref) can never build `check.sh` or publish a release. The checkout must
# have fetched tags (fetch-depth: 0 / fetch-tags: true).
#
# Usage: TAG=v1.2.3 bash tools/validate-release-tag.sh
# Exit: 0 valid existing tag, 1 otherwise.

set -euo pipefail

TAG="${TAG:-}"

if ! printf '%s' "$TAG" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$'; then
    echo "::error::ref '$TAG' is not a release tag; expected vX.Y.Z (optionally with a prerelease/build suffix)" >&2
    exit 1
fi

if ! git rev-parse -q --verify "refs/tags/${TAG}^{commit}" >/dev/null; then
    echo "::error::tag '$TAG' does not exist in this checkout; releases must come from an existing tag, not a branch" >&2
    exit 1
fi

echo "validated release tag: $TAG"

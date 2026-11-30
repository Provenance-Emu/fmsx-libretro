#!/usr/bin/env bash
set -euo pipefail
repo="$1"
tag="$2"
directory="$3"
shift 3

if gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
    echo "Release $tag already exists. Leaving its assets intact."
    exit 0
fi
test "$(gh api "repos/$repo/immutable-releases" --jq .enabled)" = true
cd "$directory"
shasum -a 256 -c SHA256SUMS
gh release create "$tag" --repo "$repo" --verify-tag --draft \
    --title "$tag" --notes "Engine source commit: $(cat SOURCE_COMMIT)" "$@" SOURCE_COMMIT SHA256SUMS
gh release edit "$tag" --repo "$repo" --draft=false

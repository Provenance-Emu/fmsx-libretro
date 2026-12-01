#!/usr/bin/env bash
set -euo pipefail
repo="$1"
tag="$2"
directory="$3"
shift 3

draft="$(gh release view "$tag" --repo "$repo" --json isDraft --jq .isDraft 2>/dev/null || true)"
if [ "$draft" = false ]; then
    echo "Release $tag already exists. Leaving its assets intact."
    exit 0
fi

test "$(gh api "repos/$repo/immutable-releases" --jq .enabled)" = true
cd "$directory"
shasum -a 256 -c SHA256SUMS
source_commit="$(cat SOURCE_COMMIT)"
if [[ ! "$source_commit" =~ ^[0-9a-f]{40}$ ]] ||
   [[ ! "$tag" =~ ^apple-.+-${source_commit:0:7}(-r[0-9]+)?$ ]]; then
    echo "Release tag $tag does not identify source commit $source_commit." >&2
    exit 1
fi

assets=("$@" SOURCE_COMMIT SHA256SUMS)
if [ "$draft" = true ]; then
    staging="$(mktemp -d)"
    trap 'rm -rf "$staging"' EXIT
    gh release download "$tag" --repo "$repo" --dir "$staging"
    expected="$(printf '%s\n' "${assets[@]}" | LC_ALL=C sort)"
    actual="$(find "$staging" -type f -exec basename {} \; | LC_ALL=C sort)"
    if [ "$expected" != "$actual" ]; then
        echo "Draft $tag has an incomplete or unexpected asset list." >&2
        exit 1
    fi
    for asset in "${assets[@]}"; do
        if ! cmp -s "$asset" "$staging/$asset"; then
            echo "Draft $tag has different bytes for $asset." >&2
            exit 1
        fi
    done
else
    gh release create "$tag" --repo "$repo" --verify-tag --draft \
        --title "$tag" --notes "Engine source commit: $source_commit" "${assets[@]}"
fi
gh release edit "$tag" --repo "$repo" --draft=false

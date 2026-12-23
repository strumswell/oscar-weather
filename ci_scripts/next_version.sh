#!/usr/bin/env bash
set -euo pipefail

last=$(git describe --tags --abbrev=0 --match 'v*.*.*')
[[ "$last" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Unexpected tag '$last', expected vX.Y.Z" >&2; exit 1; }
IFS=. read -r major minor patch <<<"${last#v}"
subjects=$(git log "$last.." --no-merges --format=%s)

if grep -qE '^[a-z]+(\(.*\))?!:' <<<"$subjects"; then
    echo "$((major + 1)).0.0"
elif grep -qE '^feat(\(.*\))?:' <<<"$subjects"; then
    echo "$major.$((minor + 1)).0"
else
    echo "$major.$minor.$((patch + 1))"
fi

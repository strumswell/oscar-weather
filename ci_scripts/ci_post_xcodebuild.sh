#!/bin/bash
set -euo pipefail

if [ ! -d "${CI_ARCHIVE_PATH:-}" ]; then
    echo "Archive does not exist, skipping Sentry upload"
    exit 0
fi

: "${SENTRY_AUTH_TOKEN:?SENTRY_AUTH_TOKEN is not set}"
SENTRY_CLI_VERSION=3.8.3
CLI="$PWD/sentry-cli"

if [ ! -x "$CLI" ]; then
    echo "Installing Sentry CLI $SENTRY_CLI_VERSION"
    curl -sfL "https://github.com/getsentry/sentry-cli/releases/download/$SENTRY_CLI_VERSION/sentry-cli-Darwin-universal" -o "$CLI"
    chmod +x "$CLI"
fi

echo "Uploading dSYM to Sentry"
"$CLI" debug-files upload --include-sources -o 'philipp-bolte' -p 'oscar' "$CI_ARCHIVE_PATH"

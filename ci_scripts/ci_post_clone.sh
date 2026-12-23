#!/usr/bin/env bash
set -euo pipefail

defaults write com.apple.dt.Xcode IDESkipPackagePluginFingerprintValidatation -bool YES

echo "OPEN_METEO_API_KEY = ${OPEN_METEO_API_KEY:?OPEN_METEO_API_KEY is not set}" > "${CI_PRIMARY_REPOSITORY_PATH:?}/Config/Secrets.xcconfig"

git fetch --tags --unshallow || git fetch --tags
version=$("$CI_PRIMARY_REPOSITORY_PATH/ci_scripts/next_version.sh")
echo "Building version $version"
sed -i '' "s/MARKETING_VERSION = .*;/MARKETING_VERSION = $version;/" "$CI_PRIMARY_REPOSITORY_PATH"/*.xcodeproj/project.pbxproj

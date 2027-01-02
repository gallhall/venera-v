#!/usr/bin/env bash
set -euo pipefail

directory=$1
version=${2#v}
if [[ ! "$version" =~ ^([0-9]+)\.([0-9])\.([0-9])$ ]]; then
  printf 'Invalid release version: %s\n' "$2" >&2
  exit 1
fi
build_number="${BASH_REMATCH[1]}${BASH_REMATCH[2]}${BASH_REMATCH[3]}"

expected=(
  "venera-v-$version+$build_number.dmg"
  "venera-v-ios-$version+$build_number.ipa"
  "venera-v-$version.apk"
  "venera-v-$version-arm64-v8a.apk"
  "venera-v-$version-armeabi-v7a.apk"
  "venera-v-$version-x86_64.apk"
  "Venera-V-$version-windows.zip"
  "Venera-V-$version-windows-installer.exe"
  "venera-v_${version}_amd64.deb"
  "venera-v_${version}_arm64.deb"
  "venera-v-$version-$build_number-x86_64.pkg.tar.zst"
)
# Windows ARM64 artifacts are for smoke tests only.
if compgen -G "$directory/Venera-V-*-windows-arm64*" >/dev/null; then
  echo "::error::Unexpected Windows ARM64 test package in release"
  exit 1
fi
missing=0
for name in "${expected[@]}"; do
  if [[ ! -s "$directory/$name" ]]; then
    printf 'Missing or empty release package: %s\n' "$name" >&2
    missing=1
  fi
done
exit "$missing"

#!/usr/bin/env bash
# Package the addon and optionally publish it to a GitHub Release.
# Everything before --publish runs locally and offline.
#
#   scripts/package-release --version 0.0.0
#   scripts/package-release --version 0.0.0 --publish
set -euo pipefail

cd "$(dirname "$0")/.."

version=""
publish=false
while [ $# -gt 0 ]; do
    case "$1" in
        --version) version="$2"; shift ;;
        --version=*) version="${1#--version=}" ;;
        --publish) publish=true ;;
        *) echo "error: unknown argument '$1'" >&2; exit 1 ;;
    esac
    shift
done

[ -n "$version" ] || { echo "error: --version is required" >&2; exit 1; }

name="Harderdrives-WowMail"
staging="build/$name"
archive="build/$name-$version.tar.gz"

rm -rf "$staging" "$archive"
mkdir -p "$staging"

cp -r ./src "$staging/"
cp "$name.toc" "$staging/"

tar -czf "$archive" -C build "$name"
rm -rf "$staging"
echo "[package-release] $archive"
tar -tzf "$archive" | sed 's/^/  /'

if $publish; then
    command -v gh >/dev/null || { echo "error: --publish needs gh on PATH" >&2; exit 1; }
    echo "[package-release] publishing GitHub Release v$version"
    gh release create "v$version" "$archive" \
        --title "$name $version" \
        --notes "$name $version"
fi

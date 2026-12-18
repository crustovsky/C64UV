#!/bin/sh
# Writes SHA256SUMS for the release files of a version: the static Linux
# tarball, the Windows zip and the pacman package, as release.yml names
# them. One line a file, by its name alone, so that `sha256sum -c
# SHA256SUMS` works in the folder they were downloaded to.
#
#   tools/checksums.sh [folder [version]]
#
# The folder holds the files and gets the list (default: dist); the version
# defaults to the one in src/main.c.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
dir="${1:-$root/dist}"
ver="${2:-$(sed -n 's/^#define C64UV_VERSION "\(.*\)"/\1/p' "$root/src/main.c")}"
cd "$dir"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for f in "c64uv-v$ver-linux-x86_64.tar.gz" "c64uv-v$ver-windows-x86_64.zip" c64uv-"$ver"-*-x86_64.pkg.tar.zst; do
    [ -f "$f" ] || { echo "checksums: no release file $f in $dir" >&2; exit 1; }
    sha256sum "$f" >> "$tmp/SHA256SUMS"
    cp "$f" "$tmp/"
done
# As whoever downloads them will: the list beside copies of the files. Only
# a list that passes replaces the one in the folder.
(cd "$tmp" && sha256sum -c --quiet SHA256SUMS)
cp "$tmp/SHA256SUMS" SHA256SUMS
echo "$dir/SHA256SUMS"

#!/bin/sh
# A release in three steps, each through a pull request where main is touched
# (main takes nothing else):
#
#   tools/release.sh X.Y.Z             branch release-X.Y.Z with the version
#                                        bumped, pushed, pull request opened
#   tools/release.sh --tag X.Y.Z       after that is merged: tag vX.Y.Z on
#                                        main and push the tag; the Release
#                                        workflow builds and attaches the files
#   tools/release.sh --checksum X.Y.Z  after the tag is up: branch
#                                        pkgbuild-X.Y.Z with the tag tarball's
#                                        checksum in the PKGBUILD, pull request
#                                        opened; once merged, the PKGBUILD is
#                                        what goes to the AUR
set -eu

# What differs between the repositories that share this script.
name=c64uv
pkgbuild=packaging/aur/PKGBUILD
version() { sed -n 's/^#define C64UV_VERSION "\(.*\)"/\1/p' src/main.c; }
bump() { # the one source of the version; the PKGBUILD follows in the checksum step,
         # since it can only point at a tag that exists
    sed -i "s/^#define C64UV_VERSION \".*\"/#define C64UV_VERSION \"$1\"/" src/main.c
    git add src/main.c
}

usage() { sed -n '2,15s/^# \{0,1\}//p' "$0" >&2; exit 2; }
step=release
case "${1:-}" in --tag) step=tag; shift ;; --checksum) step=checksum; shift ;; esac
ver="${1:-}"
echo "$ver" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || usage
cd "$(dirname "$0")/.."

die() { echo "release: $*" >&2; exit 1; }
[ "$(git branch --show-current)" = main ] || die "not on main"
[ -z "$(git status --porcelain)" ] || die "working tree not clean"
git fetch -q origin main --tags
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main is not what origin has: pull or push first"
url="$(sed -n 's/^url="\(.*\)"/\1/p' "$pkgbuild")"

case $step in
release)
    [ -z "$(git tag -l "v$ver")" ] || die "v$ver already exists"
    [ "$(version)" != "$ver" ] || die "the version is already $ver: go on with --tag $ver"
    git checkout -q -b "release-$ver"
    bump "$ver"
    git commit -q -m "Release v$ver"
    git push -q -u origin "release-$ver"
    gh pr create --base main --title "Release v$ver" --body "Version $ver. After merging: \`tools/release.sh --tag $ver\`."
    git checkout -q main
    echo "merge that, pull, then: tools/release.sh --tag $ver"
    ;;
tag)
    [ -z "$(git tag -l "v$ver")" ] || die "v$ver already exists"
    [ "$(version)" = "$ver" ] || die "main says version $(version), not $ver: is the release merged and pulled?"
    # The tag publishes what it points at: only a commit CI has passed.
    head="$(git rev-parse HEAD)"
    ci="$(gh run list --workflow ci.yml --commit "$head" --event push --json conclusion -q '.[0].conclusion')" \
        || die "cannot ask GitHub for the CI run of $head"
    [ "$ci" = success ] || die "CI for $(git rev-parse --short HEAD) on main is '${ci:-not there or still running}', not success"
    git tag -a "v$ver" -m "$name v$ver"
    git push -q origin "v$ver"
    echo "tagged and pushed v$ver; when the release is up: tools/release.sh --checksum $ver"
    ;;
checksum)
    [ -n "$(git tag -l "v$ver")" ] || die "there is no tag v$ver"
    # To a file, and looked at, before it is hashed: in a pipe only the
    # hashing is checked, and a download cut midway has a checksum too.
    tarball="$(mktemp)"
    trap 'rm -f "$tarball"' EXIT
    curl -fsSL -o "$tarball" "$url/archive/refs/tags/v$ver.tar.gz" || die "cannot fetch the tag tarball (is the repository public?)"
    [ -s "$tarball" ] || die "the tag tarball came back empty (is the repository public?)"
    gzip -t "$tarball" 2>/dev/null || die "the tag tarball is cut short or is not a tarball"
    sum="$(sha256sum "$tarball" | cut -d' ' -f1)"
    git checkout -q -b "pkgbuild-$ver"
    sed -i "s/^pkgver=.*/pkgver=$ver/; s/^pkgrel=.*/pkgrel=1/; s/^sha256sums=.*/sha256sums=('$sum')/" "$pkgbuild"
    git diff --quiet && { git checkout -q main; git branch -q -D "pkgbuild-$ver"; die "the PKGBUILD already has it"; }
    git commit -q -am "PKGBUILD: the checksum of the v$ver source tarball"
    git push -q -u origin "pkgbuild-$ver"
    gh pr create --base main --title "PKGBUILD: the checksum of the v$ver source tarball" --body "From $url/archive/refs/tags/v$ver.tar.gz. Once merged, copy the PKGBUILD to the AUR."
    git checkout -q main
    echo "merge that, then publish packaging/aur/PKGBUILD to the AUR"
    ;;
esac

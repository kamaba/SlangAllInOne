#!/bin/bash
# build-deb.sh - assemble the SLang .deb installer (runs INSIDE WSL; called by
# SlangAllInOne\scripts\build-installer-linux.ps1).
#
#   usage: build-deb.sh <payloadDir> <version> <outputDeb> [keep-zips]
#     payloadDir : WSL path to package\linux-release
#     version    : x.y.z (dpkg control Version)
#     outputDeb  : WSL path of the .deb to produce (package\dist\...)
#     keep-zips  : literal "keep-zips" keeps plugin package.zip spm
#                  distribution archives inside the payload (default: stripped)
#
# Why the /tmp staging root: dpkg-deb rejects control directories with
# group/world-writable permissions, and everything under /mnt/d (DrvFs) reads
# as 0777. Staging on WSL-native /tmp lets us set proper DEBIAN perms, then
# dpkg-deb writes the .deb straight back out to /mnt/d.
set -euo pipefail

PAYLOAD="$(cd "$1" && pwd)"
VERSION="$2"
OUT="$3"
KEEP_ZIPS="${4:-}"

ROOT=/tmp/slang-deb-build
rm -rf "$ROOT"
mkdir -p "$ROOT/DEBIAN" "$ROOT/opt/slang"

# Payload copy (purified: spm zips + vsix stripped unless keep-zips).
cp -a "$PAYLOAD/." "$ROOT/opt/slang/"
if [ "$KEEP_ZIPS" != "keep-zips" ]; then
    find "$ROOT/opt/slang/plugin" -name 'package.zip' -delete 2>/dev/null || true
fi
rm -rf "$ROOT/opt/slang/vsix"

# Mode normalization: copies from /mnt/d (DrvFs/9P) carry 0777 through
# cp -a - the deb would install world-writable files. Dirs 755, files 644,
# executables (host, future spm) 755.
find "$ROOT/opt/slang" -type d -exec chmod 755 {} +
find "$ROOT/opt/slang" -type f -exec chmod 644 {} +
chmod 755 "$ROOT/opt/slang/slang"
if [ -f "$ROOT/opt/slang/spm" ]; then chmod 755 "$ROOT/opt/slang/spm"; fi

# Debian control files from the checked-in templates.
SRC_ROOT="$(cd "$(dirname "$0")" && pwd)"
sed "s/__VERSION__/$VERSION/" "$SRC_ROOT/control" > "$ROOT/DEBIAN/control"
cp "$SRC_ROOT/preinst" "$SRC_ROOT/postinst" "$SRC_ROOT/postrm" "$ROOT/DEBIAN/"
chmod 755 "$ROOT/DEBIAN/preinst" "$ROOT/DEBIAN/postinst" "$ROOT/DEBIAN/postrm"
chmod 644 "$ROOT/DEBIAN/control"

# Build (xz compression; --root-owner-group stamps root ownership into the
# tar without needing root privileges here).
dpkg-deb --build --root-owner-group -Zxz "$ROOT" "$OUT"
rm -rf "$ROOT"
echo "deb built: $OUT"

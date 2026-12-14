#!/usr/bin/env bash
# build-package.sh - pack ios-on-linux into one file that runs on any x86-64 Linux PC:
#
#   dist/ios-on-linux-VERSION.run
#
# Whoever runs it (no root needed):  sh ios-on-linux-VERSION.run
# It unpacks into ~/.local/share/ios-on-linux, puts 'ios-on-linux' in ~/.local/bin and starts 'ios-on-linux setup'.
#   sh ios-on-linux-VERSION.run --install-only    unpack and link, no setup
#
# The package holds only these scripts (a few KB). x86Sim and Apple's iOS files are downloaded on the user's PC:
# Apple's licence does not allow passing iOS on.

set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=$(sed -n 's/^VERSION=//p' "$ROOT/ios-on-linux")
OUT="$ROOT/dist/ios-on-linux-$VERSION.run"
mkdir -p "$ROOT/dist"

payload=$(mktemp)
trap 'rm -f "$payload"' EXIT
tar -C "$ROOT" -czf "$payload" --owner=0 --group=0 --mode='u+rwX,go+rX' \
  ios-on-linux README.md LICENSE docs scripts/doctor.sh scripts/install-x86sim.sh scripts/low-memory.sh scripts/fix-swift-libs.sh
sum=$(sha256sum "$payload" | cut -d' ' -f1)

cat > "$OUT" <<EOF
#!/bin/sh
# ios-on-linux $VERSION: an iPhone simulator on Linux, set up for this PC's RAM.
# Self-extracting: a shell header, then a tar.gz of the scripts (sha256 $sum).
set -eu
DEST="\${HOME}/.local/share/ios-on-linux"
BIN="\${HOME}/.local/bin"
[ "\$(uname -m)" = x86_64 ] || { echo "ios-on-linux needs an x86-64 Linux PC (this is \$(uname -m))." >&2; exit 1; }
line=\$(awk '/^__PAYLOAD__\$/ { print NR + 1; exit }' "\$0")
tmp=\$(mktemp)
trap 'rm -f "\$tmp"' EXIT
tail -n +"\$line" "\$0" > "\$tmp"
echo "$sum  \$tmp" | sha256sum -c --status || { echo "This file is damaged (checksum mismatch). Download it again." >&2; exit 1; }
rm -rf "\$DEST.new"; mkdir -p "\$DEST.new" "\$BIN"
tar -xzf "\$tmp" -C "\$DEST.new"
rm -rf "\$DEST"; mv "\$DEST.new" "\$DEST"
ln -sf "\$DEST/ios-on-linux" "\$BIN/ios-on-linux"
echo "Installed ios-on-linux $VERSION in \$DEST (command: \$BIN/ios-on-linux)."
[ "\${1:-}" = --install-only ] && exit 0
exec "\$DEST/ios-on-linux" setup
__PAYLOAD__
EOF
cat "$payload" >> "$OUT"
chmod +x "$OUT"
cp "$OUT" "$ROOT/dist/ios-on-linux.run"   # stable name for releases/latest/download/ios-on-linux.run
( cd "$ROOT/dist" && sha256sum "$(basename "$OUT")" ios-on-linux.run > SHA256SUMS )
echo "Built $OUT ($(du -h "$OUT" | cut -f1))"
echo "Also: $ROOT/dist/ios-on-linux.run and $ROOT/dist/SHA256SUMS"

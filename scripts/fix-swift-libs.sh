#!/usr/bin/env bash
# fix-swift-libs.sh - make swift.org's Ubuntu 24.04 Swift toolchain run on newer distributions.
#
# swift.org has no build for Ubuntu 25.10/26.04 yet, so x86Sim installs the 24.04 one. It links against
# libxml2.so.2 (libxml2 2.9) and ICU 74, which newer releases replaced. This script:
#   1. finds the libraries the toolchain's programs cannot load (ldd);
#   2. downloads the Ubuntu 24.04 packages that provide them, checked against Ubuntu's published SHA-256;
#   3. puts the libraries in the toolchain's own lib folders (<toolchain>/usr/lib/swift/linux/compat),
#      with their search path pointing there.
# Nothing outside the toolchain changes; no root. Run it again after a toolchain update. Does nothing when
# every library loads.

set -euo pipefail

TC=${1:-$(ls -d "$HOME"/.local/share/x86sim-dev/toolchains/swift-*/usr 2>/dev/null | sort -V | tail -1)}
[ -d "$TC/bin" ] || { echo "No Swift toolchain found (x86sim dev setup swift installs one)."; exit 0; }
CACHE="$HOME/.cache/ios-on-linux"
SUITES="noble-updates noble-security noble"

missing() { for b in "$TC"/bin/*; do ldd "$b" 2>/dev/null | awk '/not found/ {print $1}' || true; done | sort -u; }
miss=$(missing)
echo "Swift toolchain: $TC"
if ! grep -qE '^lib(xml2\.so\.2|icu[a-z0-9]*\.so\.74)$' <<<"$miss"; then
  echo "Every library the build needs loads; nothing to fix."
  grep -q python3.12 <<<"$miss" && echo "(Swift's own lldb lacks libpython3.12; x86Sim then debugs with the system lldb.)"
  exit 0
fi
echo "Missing:"; sed 's/^/  /' <<<"$miss"

mkdir -p "$CACHE/debs"; cd "$CACHE/debs"
# Ubuntu 24.04 package index: Filename and SHA256 of each package we need
idx="$CACHE/noble-index.txt"; : > "$idx"
for s in $SUITES; do
  for host in http://security.ubuntu.com/ubuntu http://archive.ubuntu.com/ubuntu; do
    if curl -fsSL "$host/dists/$s/main/binary-amd64/Packages.gz" | gunzip \
      | awk -v s="$s" '/^Package:/{p=$2} /^Filename:/{f=$2} /^SHA256:/{if(p=="libxml2"||p=="libicu74")print p, f, $2, s}' >> "$idx"; then break; fi
  done
done
for pkg in libxml2 libicu74; do
  read -r _ file sum _ < <(grep "^$pkg " "$idx" | head -1) || { echo "No $pkg in Ubuntu 24.04's index" >&2; exit 1; }
  deb=$(basename "$file")
  if ! { [ -f "$deb" ] && echo "$sum  $deb" | sha256sum -c --status; }; then
    echo "Downloading $deb"
    curl -fsSL -o "$deb" "http://security.ubuntu.com/ubuntu/$file" || curl -fsSL -o "$deb" "http://archive.ubuntu.com/ubuntu/$file"
  fi
  echo "$sum  $deb" | sha256sum -c || { echo "Checksum mismatch for $deb: deleted" >&2; rm -f "$deb"; exit 1; }
  rm -rf "x-$pkg"; dpkg-deb -x "$deb" "x-$pkg"
done

# patchelf: the system's, or a private copy from PyPI
PE=$(command -v patchelf || true)
if [ -z "$PE" ]; then
  [ -x "$CACHE/venv/bin/patchelf" ] || { python3 -m venv "$CACHE/venv" && "$CACHE/venv/bin/pip" install -q patchelf; }
  PE="$CACHE/venv/bin/patchelf"
fi

C="$TC/lib/swift/linux/compat"; mkdir -p "$C"
cp -a x-libxml2/usr/lib/x86_64-linux-gnu/libxml2.so.2* x-libicu74/usr/lib/x86_64-linux-gnu/libicu{uc,data,i18n}.so.74* "$C/"
for f in "$C"/*.so.*.*; do [ -L "$f" ] || "$PE" --set-rpath '$ORIGIN:$ORIGIN/compat' "$f"; done
ln -sf compat/libxml2.so.2 "$TC/lib/swift/linux/libxml2.so.2"   # for programs that look in lib/swift/linux
ln -sfn swift/linux/compat "$TC/lib/compat"                      # for lld, lldb: they look in lib/
ln -sf compat/libxml2.so.2 "$TC/lib/libxml2.so.2"

left=$(missing | grep -vE 'python3\.12' || true)
if [ -n "$left" ]; then echo "Still missing:"; sed 's/^/  /' <<<"$left"; exit 1; fi
echo "Fixed: every Swift tool loads. $("$TC/bin/swift-build" --version 2>/dev/null | head -1)"

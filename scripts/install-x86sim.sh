#!/usr/bin/env bash
# install-x86sim.sh [TAG] - download x86Sim, verify it, and put two commands on PATH:
#
#   x86sim       the command line (simctl-style): x86sim install, launch, debug, logs, dev run, ...
#   x86sim-hub   the hub window (no argument), or the AppImage's own subcommands (aot, mcp, serve, version)
#
# TAG defaults to the latest stable release (e.g. v0.12.1). Nothing outside $HOME is touched:
# Darling's one root step happens later, in the hub's Setup page, after a password prompt.

set -euo pipefail

TAG="${1:-latest}"
DEST="${X86SIM_DIR:-$HOME/Applications/x86sim}"
BIN="$HOME/.local/bin"
REPO=x86sim/x86sim

if [ "$TAG" = latest ]; then api="https://api.github.com/repos/$REPO/releases/latest"
else api="https://api.github.com/repos/$REPO/releases/tags/$TAG"; fi

echo "Asking GitHub for x86Sim release '$TAG'..."
json=$(curl -fsSL "$api")
tag=$(jq -r .tag_name <<<"$json")
app_name=$(jq -r '.assets[].name | select(test("^x86sim-.*-x86_64\\.AppImage$"))' <<<"$json")
app_url=$(jq -r --arg n "$app_name" '.assets[] | select(.name == $n) | .browser_download_url' <<<"$json")
sums_url=$(jq -r '.assets[] | select(.name == "SHA256SUMS") | .browser_download_url' <<<"$json")
[ -n "$app_name" ] && [ -n "$sums_url" ] || { echo "release $tag has no AppImage or SHA256SUMS" >&2; exit 1; }

mkdir -p "$DEST" "$BIN"
cd "$DEST"
if [ -f "$app_name" ] && grep -q " $app_name\$" SHA256SUMS 2>/dev/null && sha256sum -c --status --ignore-missing SHA256SUMS; then
  echo "$app_name is already here and verified."
else
  echo "Downloading $app_name ($tag)..."
  curl -fL --retry 3 -o SHA256SUMS.new "$sums_url"
  curl -fL --retry 3 -C - -o "$app_name.part" "$app_url"
  mv "$app_name.part" "$app_name"
  mv SHA256SUMS.new SHA256SUMS
  sha256sum -c --ignore-missing SHA256SUMS || { echo "checksum mismatch: deleting $app_name" >&2; rm -f "$app_name"; exit 1; }
fi
chmod +x "$app_name"

# Both wrappers pick the newest AppImage in $DEST, so an update needs no new wrapper.
pick='app=$(ls -1 "'"$DEST"'"/x86sim-*-x86_64.AppImage 2>/dev/null | sort -V | tail -1)
[ -n "$app" ] || { echo "x86Sim AppImage not found in '"$DEST"'; run ios-on-linux/scripts/install-x86sim.sh" >&2; exit 1; }'
cat > "$BIN/x86sim" <<EOF
#!/usr/bin/env bash
# x86Sim command line. Written by ios-on-linux/scripts/install-x86sim.sh
$pick
exec "\$app" x86sim "\$@"
EOF
cat > "$BIN/x86sim-hub" <<EOF
#!/usr/bin/env bash
# x86Sim hub window (no argument), or an AppImage subcommand. Written by ios-on-linux/scripts/install-x86sim.sh
$pick
exec "\$app" "\$@"
EOF
chmod +x "$BIN/x86sim" "$BIN/x86sim-hub"

echo
echo "Installed x86Sim $tag:"
echo "  $DEST/$app_name"
echo "  $BIN/x86sim       (command line)"
echo "  $BIN/x86sim-hub   (the hub window: Setup, devices, Develop)"
echo
echo "Next: scripts/low-memory.sh if this machine has under 8 GB of RAM, then run: x86sim-hub"

#!/usr/bin/env bash
# doctor.sh - is this Linux machine ready to run the iOS Simulator through x86Sim?
#
# Read-only: it changes nothing. Each line is OK, WARN (works, but slower or riskier)
# or FAIL (x86Sim will not run), with the fix after "->".

set -u

if [ -t 1 ]; then G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; B=$'\e[1m'; N=$'\e[0m'; else G='' Y='' R='' B='' N=''; fi
fails=0; warns=0
ok()   { printf '%s[ OK ]%s %s\n'   "$G" "$N" "$1"; }
warn() { printf '%s[WARN]%s %s\n'   "$Y" "$N" "$1"; [ -n "${2:-}" ] && printf '       -> %s\n' "$2"; warns=$((warns+1)); }
fail() { printf '%s[FAIL]%s %s\n'   "$R" "$N" "$1"; [ -n "${2:-}" ] && printf '       -> %s\n' "$2"; fails=$((fails+1)); }
info() { printf '[INFO] %s\n' "$1"; }
section() { printf '\n%s%s%s\n' "$B" "$1" "$N"; }
gib() { awk -v k="$1" 'BEGIN { printf "%.1f", k/1048576 }'; }   # kB -> GiB
ver_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]; }  # $1 >= $2

HERE=$(cd "$(dirname "$0")" && pwd)
APPDIR="${X86SIM_DIR:-$HOME/Applications/x86sim}"
DATA="$HOME/.local/share/x86sim"

section "CPU and system"
arch=$(uname -m)
[ "$arch" = x86_64 ] && ok "x86-64 CPU" || fail "CPU is $arch" "x86Sim needs an x86-64 PC"
model=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ //')
missing=""
for f in sse4_1 popcnt cx16; do grep -qw "$f" /proc/cpuinfo || missing="$missing $f"; done
[ -z "$missing" ] && ok "CPU features SSE4.1, POPCNT, CX16 ($model)" || fail "CPU lacks:$missing" "x86Sim's translator needs them"
kver=$(uname -r | cut -d- -f1)
if ver_ge "$kver" 6.11; then ok "kernel $kver (6.11+ has PROCMAP_QUERY, the fast path)"
else warn "kernel $kver is older than 6.11" "it runs, slower; install a newer (HWE) kernel"; fi
glibc=$(ldd --version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+$')
if [ -n "$glibc" ] && ver_ge "$glibc" 2.39; then ok "glibc $glibc"
else fail "glibc ${glibc:-unknown} (needs 2.39+)" "use Ubuntu 24.04+, Debian 13, Fedora 39+ or Arch"; fi

section "Memory (x86Sim: 8 GB minimum, 16 GB recommended; an idle iPhone uses ~0.9 GB)"
total_kb=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
avail_kb=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
if [ "$total_kb" -ge 7800000 ]; then ok "RAM $(gib "$total_kb") GiB"
else warn "RAM $(gib "$total_kb") GiB, below x86Sim's 8 GB minimum" "run scripts/low-memory.sh (zram, unused crash-kernel memory, x86Sim limits)"; fi
if [ "$avail_kb" -ge 3145728 ]; then ok "available now: $(gib "$avail_kb") GiB"
else
  warn "available now: $(gib "$avail_kb") GiB (x86Sim refuses a boot under 3 GiB unless its limit is lowered)" \
       "close browsers before starting a phone; the biggest users right now are below"
  ps -eo rss=,comm= | awk '{r=$1; $1=""; sub(/^ +/, ""); m[$0]+=r} END {for (c in m) printf "%d\t%s\n", m[c]/1024, c}' \
    | sort -rn | head -5 | awk -F'\t' '{printf "         %6d MB  %s\n", $1, $2}'
fi
if swapon --show=NAME --noheadings 2>/dev/null | grep -q zram; then ok "zram swap is on (x86Sim lets devices swap to it)"
else warn "no zram swap (devices may not swap, so a low-memory boot risks the OOM killer)" "scripts/low-memory.sh --zram"; fi
crash_kb=$(( $(cat /sys/kernel/kexec_crash_size 2>/dev/null || echo 0) / 1024 ))
if [ "$crash_kb" -gt 0 ]; then
  if grep -qs '^USE_KDUMP=0' /etc/default/kdump-tools; then
    warn "$((crash_kb/1024)) MB of RAM is reserved for a crash kernel, but kdump is off (USE_KDUMP=0)" "scripts/low-memory.sh --no-crashkernel (then reboot)"
  else info "$((crash_kb/1024)) MB of RAM is reserved for kdump (crashkernel=)"; fi
fi
for d in /sys/class/drm/card*/device; do
  [ "$(cat "$d/vendor" 2>/dev/null)" = 0x1002 ] || continue
  vram=$(cat "$d/mem_info_vram_total" 2>/dev/null || echo 0)
  [ "$vram" -gt 0 ] && info "AMD integrated GPU keeps $((vram/1048576)) MB of RAM as VRAM (BIOS 'UMA frame buffer size' may lower it)"
done

section "Darling (the macOS system-call layer)"
userns_blocked=0
[ "$(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null || echo 0)" = 1 ] && userns_blocked=1
if [ -e /opt/x86sim/darling/bin/darling ]; then
  if [ -u "$(readlink -f /opt/x86sim/darling/bin/darling)" ]; then ok "Darling installed in /opt/x86sim (system mode)"
  else warn "/opt/x86sim/darling/bin/darling is not setuid" "re-run Setup's Darling step in the hub"; fi
elif [ "$userns_blocked" = 1 ]; then
  info "AppArmor restricts unprivileged user namespaces (Ubuntu's default). x86Sim 0.13+ may still run Darling"
  info "  without root (check: 'x86sim version' says userns mode); otherwise Setup asks for your password once"
else ok "unprivileged user namespaces allowed: x86Sim can run Darling without root (userns mode)"; fi
command -v pkexec >/dev/null && ok "pkexec present (for Setup's one password prompt)" || warn "no pkexec" "Setup will show a sudo command to run instead"
if command -v systemctl >/dev/null && systemctl --user is-system-running >/dev/null 2>&1; then ok "systemd user manager (per-device memory/CPU caps work)"
else warn "no systemd user manager" "devices run without per-device caps"; fi
grep -qw overlay /proc/filesystems || modinfo overlay >/dev/null 2>&1 && ok "overlayfs available" || fail "no overlayfs" "Darling's containers need it"

section "GPU (Metal is drawn through Vulkan)"
loader=$(/sbin/ldconfig -p 2>/dev/null | awk '/libvulkan\.so\.1 .*x86-64/ {print $NF; exit}')
[ -n "$loader" ] && ok "Vulkan loader present ($loader)" \
  || warn "no Vulkan loader" "sudo apt install libvulkan1 (without it, x86Sim draws on the CPU with its own lavapipe)"
# shellcheck disable=SC2010
icds=$(ls /usr/share/vulkan/icd.d/ /etc/vulkan/icd.d/ 2>/dev/null | grep -oE '^(nvidia|radeon|intel)[a-z_]*' | sort -u | tr '\n' ' ')
[ -n "$icds" ] && ok "Vulkan drivers: $icds" || warn "no hardware Vulkan driver found" "devices will draw on the CPU (slow)"
lsmod 2>/dev/null | grep -q '^nvidia ' && ok "NVIDIA proprietary driver loaded ($(grep -oE '[0-9]+\.[0-9]+\.[0-9]+' /proc/driver/nvidia/version 2>/dev/null | head -1))"
if [ -e /dev/udmabuf ]; then
  if [ -r /dev/udmabuf ] && [ -w /dev/udmabuf ]; then ok "/dev/udmabuf read-write (AMD: GPU buffers are shared, not copied)"
  else warn "/dev/udmabuf not read-write for you" "on AMD, buffers get copied: add a udev rule or ACL for your user"; fi
fi
for n in /dev/dri/renderD*; do [ -e "$n" ] || continue
  { [ -r "$n" ] && [ -w "$n" ]; } && ok "GPU node $n usable" || warn "GPU node $n not usable by you" "add yourself to the 'render' group"; done

section "Disk"
free_gb=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc 0-9)
if [ "$free_gb" -ge 45 ]; then ok "${free_gb} GB free in \$HOME (iOS needs ~45 GB while it downloads, ~27 GB after)"
else fail "${free_gb} GB free in \$HOME" "x86Sim needs ~45 GB free while iOS downloads and unpacks"; fi

section "x86Sim"
app=$(ls -1 "$APPDIR"/x86sim-*-x86_64.AppImage 2>/dev/null | sort -V | tail -1)
if [ -n "$app" ]; then
  [ -x "$app" ] && ok "AppImage: $app" || warn "AppImage not executable: $app" "chmod +x '$app'"
else warn "x86Sim not downloaded" "$HERE/install-x86sim.sh"; fi
command -v x86sim >/dev/null && ok "x86sim command on PATH ($(command -v x86sim))" || warn "no x86sim command on PATH" "$HERE/install-x86sim.sh"
if [ -d "$DATA/runtimes" ] && [ -n "$(ls -A "$DATA/runtimes" 2>/dev/null)" ]; then
  # shellcheck disable=SC2010
  ok "runtimes: $(ls "$DATA/runtimes" | grep -v geo-seed | tr '\n' ' ')"
else info "no iOS runtime yet (the hub's Setup page downloads iOS 27.2, ~8 GB, from Apple)"; fi
for t in bwrap secret-tool; do command -v "$t" >/dev/null || info "$t missing (only needed for Xcode-project builds / Apple ID keyring)"; done

printf '\n%s%d problem(s), %d warning(s).%s\n' "$B" "$fails" "$warns" "$N"
[ "$fails" -eq 0 ]

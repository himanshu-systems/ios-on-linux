#!/usr/bin/env bash
# low-memory.sh - make room for x86Sim on a machine under its 8 GB minimum.
#
#   --zram             compressed swap in RAM (systemd's zram-generator; zstd, the size of RAM).
#                      x86Sim lets devices swap only to zram: device memory compresses ~4:1.
#   --no-crashkernel   stop reserving RAM for a crash kernel that kdump-tools does not use
#                      (USE_KDUMP=0). Takes effect after a reboot. Undo: --undo-no-crashkernel
#   --x86sim           x86Sim limits for a small machine: one device at a time, boot with 2 GB free,
#                      devices may also swap to disk once zram is full.
#   --all              the three above
#
# Root steps run through sudo and print each command first. Run it in a normal terminal
# (sudo needs to ask for your password).

set -euo pipefail

do_zram=0 do_crash=0 undo_crash=0 do_sim=0
[ $# -gt 0 ] || { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
for a in "$@"; do
  case "$a" in
    --zram) do_zram=1 ;;
    --no-crashkernel) do_crash=1 ;;
    --undo-no-crashkernel) undo_crash=1 ;;
    --x86sim) do_sim=1 ;;
    --all) do_zram=1 do_crash=1 do_sim=1 ;;
    *) echo "unknown option: $a" >&2; exit 1 ;;
  esac
done

run() { printf '+ %s\n' "$*"; "$@"; }

if [ "$do_zram" = 1 ]; then
  echo "== zram: compressed swap in RAM"
  if swapon --show=NAME --noheadings | grep -q zram; then
    echo "zram swap is already on:"; swapon --show
  else
    gen=""
    for g in /usr/lib/systemd/system-generators/zram-generator /lib/systemd/system-generators/zram-generator; do
      [ -x "$g" ] && gen=$g
    done
    if [ -z "$gen" ]; then
      if   command -v apt-get >/dev/null; then run sudo apt-get install -y systemd-zram-generator
      elif command -v dnf     >/dev/null; then run sudo dnf install -y zram-generator
      elif command -v pacman  >/dev/null; then run sudo pacman -S --needed --noconfirm zram-generator
      elif command -v zypper  >/dev/null; then run sudo zypper install -y zram-generator
      else echo "Install your distribution's zram-generator package, then run this again." >&2; exit 1; fi
    fi
    conf=$'[zram0]\nzram-size = ram\ncompression-algorithm = zstd\nswap-priority = 100\n'
    printf '+ sudo tee /etc/systemd/zram-generator.conf <<EOF\n%sEOF\n' "$conf"
    printf '%s' "$conf" | sudo tee /etc/systemd/zram-generator.conf >/dev/null
    run sudo systemctl daemon-reload
    run sudo systemctl start systemd-zram-setup@zram0.service
    swapon --show
  fi
  echo "Disk swap (if any) stays as a last resort, at a lower priority than zram."
fi

cfg=/etc/default/grub.d/kdump-tools.cfg
if [ "$do_crash" = 1 ]; then
  echo "== crash-kernel reservation"
  reserved=$(( $(cat /sys/kernel/kexec_crash_size 2>/dev/null || echo 0) / 1048576 ))
  if ! grep -qs '^USE_KDUMP=0' /etc/default/kdump-tools; then
    echo "kdump is enabled here (USE_KDUMP is not 0): leaving its ${reserved} MB alone."
  elif [ ! -f "$cfg" ]; then
    echo "$cfg is not there: nothing to disable (reserved now: ${reserved} MB; a reboot may still be pending)."
  else
    echo "kdump is off (USE_KDUMP=0) but ${reserved} MB is reserved for it at every boot by $cfg."
    run sudo mv "$cfg" "$cfg.disabled"
    run sudo update-grub
    echo "Reboot to get the ${reserved} MB back. Undo: $0 --undo-no-crashkernel"
  fi
fi
if [ "$undo_crash" = 1 ]; then
  [ -f "$cfg.disabled" ] && { run sudo mv "$cfg.disabled" "$cfg"; run sudo update-grub; echo "Reboot to reserve it again."; } \
    || echo "$cfg.disabled not found: nothing to undo."
fi

if [ "$do_sim" = 1 ]; then
  echo "== x86Sim limits"
  command -v x86sim >/dev/null || { echo "x86sim not on PATH: run scripts/install-x86sim.sh first" >&2; exit 1; }
  # One device at a time; a boot may start with 2 GB available (default 3 GB);
  # devices may swap (default: only when every swap device is zram, and this machine also has /swap.img).
  run x86sim limits set X86SIM_MAX_DEVICES=1 X86SIM_MIN_FREE_MEM=2G X86SIM_DEVICE_SWAP=on
  run x86sim limits
fi

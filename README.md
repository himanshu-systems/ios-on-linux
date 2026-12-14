# iOS on Linux

Boot an iPhone simulator on any x86-64 Linux PC with one command, and build, run and debug iOS apps on it.
No Mac, no iPhone, nothing paid.

```sh
curl -fsSL -o ios-on-linux.run https://github.com/himanshu-systems/ios-on-linux/releases/latest/download/ios-on-linux.run
sh ios-on-linux.run
```

That one file checks your PC, installs [x86Sim](https://github.com/x86sim/x86sim), makes room in RAM, downloads
iOS from Apple, creates an iPhone trimmed for your RAM, boots it and opens its window. Afterwards, an
**iPhone Simulator** entry in your app menu boots it again with one click.

How the pieces fit, with a diagram of each flow: [docs/how-it-works.html](docs/how-it-works.html).

## What it runs

The idea behind this project was a "Wine for iOS": map iOS's kernel calls onto Linux and Apple's ARM chip onto
x86. That adapter exists: **x86Sim** (GPL-3.0) runs **Apple's own iOS 27.2 Simulator** on Linux. This repo is the
one-command installer and tuning around it.

| Layer | iOS expects | What runs instead |
|---|---|---|
| Kernel | Apple's XNU: BSD calls, Mach ports | **Darling**: answers XNU and Mach calls with Linux ones |
| CPU | Apple ARM64 | **libarm64jit** on dynarmic: ARM64 translated to x86-64, mostly ahead of time |
| GPU | Metal | **metal2vulkan**: Metal and its shaders on Vulkan |
| The Mac around it | display, touch, audio | x86Sim's stand-ins: `simfb`, `indigohid`, `simaudio` |
| iOS | | Apple's simulator runtime, downloaded from Apple on your PC (never redistributed) |

## Requirements

| | Minimum | Notes |
|---|---|---|
| CPU | x86-64 with SSE4.1 | Not ARM Linux, not Windows or macOS |
| Linux | kernel 6.11+, glibc 2.39+, systemd | Tested on Ubuntu 26.04; any recent distribution should work |
| GPU | Vulkan driver | NVIDIA, AMD or Intel; a CPU fallback exists |
| RAM | 8 GB (works on 6 GB with this repo's settings) | See [RAM tiers](#ram-tiers) |
| Disk | 45 GB free while iOS unpacks, ~30 GB after | |
| Network | about 8 GB for iOS; more for Xcode if you build apps | |

Check a PC without changing anything: `ios-on-linux check`.

## Commands

```sh
ios-on-linux setup        # everything up to a booted iPhone (what the .run file starts)
ios-on-linux start        # boot the phone
ios-on-linux open         # open its window (also http://127.0.0.1:7380/)
ios-on-linux stop
ios-on-linux status       # phones, memory, limits
ios-on-linux plan         # the RAM tier and settings for this PC

ios-on-linux dev-setup    # everything to build apps (below)
ios-on-linux new hello    # a new Flutter app
ios-on-linux run hello    # build it, install it on the phone, launch it
```

Settings: `IOL_PHONE` (phone name), `IOL_MODEL` (default `iPhone 17 Pro`), `IOL_RUNTIME` (iOS build, default
`24B8117` = iOS 27.2), `IOL_TIER`, `IOL_YES=1` (answer yes to every question).

## Building apps

`ios-on-linux dev-setup` installs, into your home folder:

- the system packages xtool needs (one `sudo apt` prompt);
- Swift from swift.org, x86Sim's compiler fixes, xtool, CocoaPods and pymobiledevice3;
- Flutter (optional);
- **Apple's iOS SDK**, built from Xcode. Apple only lets an Apple ID download Xcode after two steps, both free:
  1. sign in when asked (you type the password and the code; it stays in your keyring);
  2. accept the **Apple Developer Agreement** once at <https://developer.apple.com/account>. Skip anything that
     asks for $99.

Then `x86sim dev run` builds Swift/SwiftUI, Flutter, React Native and Expo, Kotlin Multiplatform, .NET, Rust and
Xcode projects. Debugging: `x86sim debug` (LLDB), `x86sim logs`, `x86sim profile`. See x86Sim's
[BUILDING-APPS.md](https://github.com/x86sim/x86sim/blob/main/docs/BUILDING-APPS.md).

**Ubuntu 25.10/26.04 fix.** swift.org has no Swift build for these yet, and the 24.04 build needs libxml2 2.9 and
ICU 74. `scripts/fix-swift-libs.sh` (run by `dev-setup`) puts Ubuntu 24.04's copies, checked against Ubuntu's
published SHA-256 sums, inside the Swift toolchain's own folder. Nothing system-wide changes.

## RAM tiers

`setup` picks settings from the RAM Linux can use:

| Tier | RAM | Boot profile | Features | Screen | Also |
|---|---|---|---|---|---|
| small | under 7.5 GB | `slim`: 36 iOS programs instead of 117 | `minimal`, Wallet off | 2x (`fidelity fast`) | zram, one phone at a time |
| medium | 7.5–15 GB | `std` | `lean`, Wallet off | 3x | zram offered, one phone |
| large | 15 GB+ | `std` | all | 3x | x86Sim defaults |

Measured on a 6 GB laptop (Ryzen 5 5600H, GTX 1650, Ubuntu 26.04, small tier):

| | First boot | Later boots |
|---|---|---|
| Time to the home screen | 106 s (pre-translating iOS meanwhile) | 27–46 s |
| The phone's own memory | 3.1 GB + 2.6 GB in zram | ~0.8 GB (plus cache Linux can drop) |

Why it needs this much and every way to trim it: [docs/MEMORY.md](docs/MEMORY.md).

## What does not work

- App Store apps: they are encrypted for the iPhone that bought them. Your own builds, ad-hoc and enterprise builds
  work.
- Hardware a simulator lacks: camera, Bluetooth, NFC, Apple Pencil.
- Speed: iOS's code is translated from ARM, so CPU-heavy code and JavaScript run slower than on a Mac; drawing runs
  on the GPU at about Mac speed. Hot reload does not work. [docs/NATIVE-X86.md](docs/NATIVE-X86.md) describes a
  faster, untranslated mode for iOS 26 that does not exist yet.

## Know before you install

- **Apple's licence.** Apple's terms allow Xcode, its SDKs and simulators only on Apple-branded computers. Running
  them on Linux conflicts with that. This repo contains nothing from Apple: each copy is downloaded from Apple onto
  your PC. The decision is yours.
- **Root.** `setup` itself needs none. It asks for sudo only to turn on zram, and to stop reserving RAM for a crash
  kernel that is switched off. If your distribution blocks user namespaces, x86Sim may ask once to install Darling in
  `/opt/x86sim`.
- **Young software.** x86Sim is weeks old. The hub listens on 127.0.0.1 only; don't use its sharing options
  (`--funnel`, `--cloudflared`, `--listen 0.0.0.0`) unless you mean to.

## Repository

| Path | What |
|---|---|
| `ios-on-linux` | The command: setup, start, open, dev-setup, run |
| `scripts/doctor.sh` | Read-only check of a PC |
| `scripts/install-x86sim.sh` | Downloads x86Sim and checks it against the release's SHA256SUMS |
| `scripts/low-memory.sh` | zram, the crash-kernel reservation, x86Sim's limits |
| `scripts/fix-swift-libs.sh` | The Swift fix for newer Ubuntu releases |
| `scripts/build-package.sh` | Builds `dist/ios-on-linux.run`, the one-file installer |
| `docs/` | How it works, research, memory, the native x86 idea |

Release: set `VERSION` in `ios-on-linux`, then push a tag `vVERSION`. The workflow checks the scripts, builds the
`.run` file and publishes it.

## Undo everything

```sh
ios-on-linux uninstall
rm -rf ~/.local/share/x86sim ~/.cache/x86sim ~/.local/share/x86sim-dev ~/.local/share/ios-on-linux ~/.local/bin/ios-on-linux
sudo rm -rf /opt/x86sim                                   # only if x86Sim installed Darling there
scripts/low-memory.sh --undo-no-crashkernel
sudo rm /etc/systemd/zram-generator.conf                  # zram off at the next reboot
```

## Authors

- **Himanshu Chavda** ([@himanshu-systems](https://github.com/himanshu-systems)): idea, testing, maintainer
- **Claude** (Anthropic's AI model, through Claude Code): research, scripts and docs, written together

## Credits

[x86Sim](https://github.com/x86sim/x86sim) and the projects it builds on: Darling, dynarmic, metal2vulkan, xtool,
ipsw. This repo only installs and tunes them. Licence: MIT ([LICENSE](LICENSE)).

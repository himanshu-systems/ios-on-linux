# Running iOS apps on Linux: what exists (December 2026)

Question: can iOS apps be run, tested and debugged on an x86-64 Linux PC (here: Ryzen 5 5600H, 6 GB usable RAM),
natively, with free tools, without an iPhone?

## The idea, and what it really takes

A "Wine for iOS" needs more than a system-call mapper and a CPU mapper:

1. **Loader**: iOS programs are Mach-O files linked by dyld against a shared cache; Linux loads ELF.
2. **CPU**: iOS code is arm64; the Ryzen is x86-64. Translating it is solved work (QEMU, dynarmic, as Switch
   emulators show).
3. **Kernel ABI**: XNU's BSD calls (close to Linux), Mach traps and ports (no Linux equivalent), kqueue, ulock,
   workqueues, the commpage. Darling has done most of this for macOS.
4. **Frameworks**: UIKit, SwiftUI, Foundation, CoreAnimation are closed source. Either rewrite them (Wine has
   spent 33 years on Win32; touchHLE does it for 2008-era apps) or run Apple's own, which then need launchd, XPC,
   backboardd, SpringBoard and the rest of iOS's services.
5. **GPU**: since iOS 13 everything on screen goes through Metal; Linux has Vulkan.
6. **Display, input, audio**: frames to a window, mouse to touch, sound to PipeWire.

Running Apple's own frameworks is the only route that reaches real apps. Apple ships iOS's userland for Macs as the
**iOS Simulator runtime**, the Android-x86-image equivalent. Since iOS 26 it is arm64-only, so a CPU translator is
needed on x86-64. That combination is what x86Sim built.

## Options compared

| Approach | Project | State in December 2026 | For this laptop |
|---|---|---|---|
| Apple's iOS Simulator on Linux: Darling + arm64 translator + Metal on Vulkan | [x86Sim](https://github.com/x86sim/x86sim) (GPL-3.0) | v0.12.1 (2026-12-08). Boots iOS 27.2 to the home screen in about 14 s on its developers' machine; installs and runs apps; LLDB, XCTest, CPU profiler, Web Inspector, `simctl`-style CLI, MCP tools; builds Swift, React Native, Flutter, KMP, .NET, Rust and Xcode projects on Linux. 8 GB RAM minimum | **Chosen.** Below its RAM minimum, so zram and limits are needed |
| Agent and CI layers on x86Sim | [agent-sim](https://github.com/Developing-Gamer/agent-sim) (Apache-2.0), [nomac-ios-sim](https://github.com/consultantstanleymn/nomac-ios-sim) (MIT) | Weeks old; ask for 15–16 GB RAM | Not needed: x86Sim has its own CLI and MCP |
| Darling-based macOS userland | [juicebox](https://github.com/AttilaTheFun/juicebox) (GPL-3.0) | arm64 Linux hosts only; iOS simulator boots and draws (2026-12-01), apps not tried | No (x86-64 host) |
| Reimplemented iOS frameworks | [iosim](https://github.com/joethedev5/iosim) (MIT) | Own Mach-O loader, ObjC runtime and UIKit/Foundation-lite; runs its own test binaries, not Apple's runtime | Not for real apps |
| Reimplemented iPhone OS, 32-bit | [touchHLE](https://github.com/touchHLE/touchHLE) | v0.3.0 (Oct 2026): iPhone OS 2.x – iOS 4.0 games | Not for current apps |
| Whole-iPhone emulation (QEMU) | [Inferno](https://github.com/ChefKissInc/Inferno), archived 2026-11-01; forks such as [wiiandigroup/Inferno](https://github.com/wiiandigroup/Inferno) | iOS 14.0 beta partly (taps, no swipe-to-unlock); iOS 26 restores but doesn't reach setup; iOS 27 doesn't boot. Reported 16–32 GB RAM, no KVM help for arm64 on x86 | No |
| Full macOS virtual machine on Windows | [WSM](https://github.com/mxhm11cr/WSM) "Windows Subsystem for macOS" (Apache-2.0) | v0.2.7 (2026-12-10). Windows-only. Runs macOS Tahoe in QEMU with WHPX and OpenCore, downloaded from Apple, then streams app windows to Windows. Xcode and iOS Simulator work. For the Simulator it asks for 16 GB in the PC and 8 GB for the VM; about 20 GB of disk. Not code-signed; AMD has had little testing | No: Windows-only, and needs about 3× this laptop's RAM. Running macOS on non-Apple hardware also breaks Apple's licence |
| macOS compatibility layer | [Darling](https://github.com/darlinghq/darling) | CLI programs work; GUI at "hello world" level; arm64 via dynarmic experimental; AI-assisted development since Nov 2026 | Used inside x86Sim |
| Real iPhone from Linux | [xtool](https://github.com/xtool-org/xtool), [pymobiledevice3](https://github.com/doronz88/pymobiledevice3) | Build, sign (free Apple ID), install, launch, logs, debugserver + LLDB | Needs an iPhone (x86Sim's `x86sim dev device` drives both) |
| Research precedent | Cider (Columbia University, ASPLOS 2014) | Ran iOS apps on ARM Android tablets with an XNU system-call personality in the Linux kernel and iOS's own frameworks | The original "syscall mapper" design |

## Why use x86Sim instead of building one

x86Sim is the design this project was going to build: a Darling-based kernel layer, an arm64-to-x86-64
translator and Metal on Vulkan, around Apple's simulator runtime. Its repository has over 2,100 commits.
Rebuilding it would take months and end in the same place. The useful work here is to make it run well on a 6 GB
machine and to contribute fixes back if this machine hits bugs.

## Sources

- x86Sim: [README](https://github.com/x86sim/x86sim), [USAGE](https://github.com/x86sim/x86sim/blob/main/docs/USAGE.md), [LIMITS](https://github.com/x86sim/x86sim/blob/main/docs/LIMITS.md), [DEBUGGING](https://github.com/x86sim/x86sim/blob/main/docs/DEBUGGING.md), [BUILDING-APPS](https://github.com/x86sim/x86sim/blob/main/docs/BUILDING-APPS.md), [RELEASE](https://github.com/x86sim/x86sim/blob/main/docs/RELEASE.md), [releases](https://github.com/x86sim/x86sim/releases)
- WSM: [README](https://github.com/mxhm11cr/WSM) (requirements, resource table, FAQ), [releases](https://github.com/mxhm11cr/WSM/releases)
- Inferno: [ChefKissInc/Inferno](https://github.com/ChefKissInc/Inferno), [wiiandigroup/Inferno](https://github.com/wiiandigroup/Inferno), [20kiwy/inferno-ios26](https://github.com/20kiwy/inferno-ios26), [Legasitech/ios-emulator-linux](https://github.com/Legasitech/ios-emulator-linux)
- Darling: [Phoronix, Nov 2026](https://phoronix.com/news/Darling-Using-AI-macOS-Linux), [Linuxiac](https://linuxiac.com/darling-turns-to-ai-to-accelerate-macos-compatibility-on-linux/), [Neowin](https://neowin.net/news/this-project-is-now-using-ai-to-build-a-wine-like-layer-for-running-macos-apps-on-linux), [system-call emulation docs](https://docs.darlinghq.org/internals/basics/system-call-emulation.html)
- touchHLE: [Wikipedia](https://en.wikipedia.org/wiki/TouchHLE), [GitHub](https://github.com/touchHLE/touchHLE)
- metal2vulkan: [willi/metal2vulkan](https://github.com/willi/metal2vulkan), [Darling issue #390](https://github.com/darlinghq/darling/issues/390)
- iOS 26+ simulator runtimes being arm64-only: [Apple Developer Forums 796224](https://developer.apple.com/forums/thread/796224), iosim's ARCHITECTURE.md
- xtool: [README](https://github.com/xtool-org/xtool), [releases](https://github.com/xtool-org/xtool/releases); pymobiledevice3: [docs](https://doronz88.github.io/pymobiledevice3/latest/)
- Syscall User Dispatch (another way to trap XNU calls on Linux): [kernel docs](https://docs.kernel.org/admin-guide/syscall-user-dispatch.html)

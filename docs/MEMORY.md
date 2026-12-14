# Why x86Sim needs so much memory, and how to trim it

Figures are x86Sim's own: its docs and source (`docs/PARITY.md`, `docs/ARCHITECTURE.md`,
`cli/libexec/arm64/features-def.json`, `tools/launcher/core/src/boot/jobs.rs`, as of 2026-12-08). Costs are PSS
measured on a booted device by x86Sim's developers, not yet on this laptop.

## Where the memory goes

An idle iPhone costs about **0.9 GB** (all features on: about 1.0 GB). Four things add up to that:

1. **A whole iOS, not one app.** The default boot (`std`) starts **117 background programs**: notifications,
   search, Wallet, location, Siri, keyboard, photo library and more, each its own process, as on a real iPhone
   (which has 8–12 GB of RAM).
2. **Translation, per process.** Every one of those programs is arm64 code translated to x86-64 while it runs.
   Each process keeps its own translations (beyond the shared pre-translated image), translator state for every
   thread and an 8 MB guest stack per thread. x86Sim's notes: "every process carries a few hundred MB under the
   JIT"; the notification daemon (`usernotificationsd`) alone is about 400–450 MB RSS (resident memory) under the
   translator.
3. **The screen.** CoreAnimation's swapchains are shared memory (no GPU-private surfaces, no compression), and every
   finished frame is copied into a ring that the hub and screenshots read. One full-screen buffer of an iPhone 17
   Pro at 3x (1206 × 2622) is 12.6 MB.
4. **Around the phone.** `darlingserver` (Mach IPC for every process), `mtlvk` (Metal on Vulkan), the hub and its
   browser window; while developing, the Swift compiler (peaks of 1–2 GB) and LLDB.

On this laptop, 6.1 GB is usable, and the desktop, Brave, Firefox and Claude already hold about 4.5 GB of it.

## The knobs

### How many background programs: the boot profile (`A64_JOBS`)

| Profile | Programs | What runs |
|---|---|---|
| `min` | 26 | Core services only (preferences, notify, launch services, security, logging); no home screen |
| `slim` | 36 | `min` + backboardd, SpringBoard, keyboard, Siri's on-demand parts, sleepd: the home screen and one app |
| `std` (default) | 117 | What an app might ask for: notifications, location, Wallet, search, photos, maps, ... |
| `full` | 118 | `std` + widgets |

`slim` leaves out `usernotificationsd` (the 400–450 MB above) and every service an app does not obviously need. An
app that uses notifications, location or the photo library needs `std` (with the features below turned off
instead).

### What an `std` boot carries: features (`features.json`, the hub's toggles)

| Feature | Default | Cost (PSS) | Paid |
|---|---|---|---|
| widgets | off | ~750 MB | at boot |
| wallpaper (live) | off | 207 MB | at boot |
| wallet | on | 194 MB | at boot |
| spotlight (search) | on | 142 MB | at boot |
| location | on | 94 MB | at boot |
| xctest (UI tests) | on | 440 MB | only while a UI test runs |
| photos | on | 151 MB | when used |
| maps | on | 116 MB | when used |
| siri | on | 60 MB | when used |
| keyboard | on | 55 MB | when used |
| files | on | 55 MB | when used |
| webinspector | on | 21 MB | when used |

Presets: `lean` turns off wallpaper, spotlight, siri and widgets; `minimal` also maps, photos, files and location.
Neither turns off wallet (194 MB at every boot), which only the Wallet app needs.

### Other settings

| Setting | Effect |
|---|---|
| `x86sim fidelity fast` | An iPhone drawn at 2x instead of 3x, with fewer effects: 44% of the pixels |
| A smaller model (iPhone 11: 828 × 1792) | Fewer pixels in every screen buffer |
| Jetsam (on by default) | Ends idle extensions, suspended background apps and idle daemons, as iOS would |
| KSM (`x86sim pool ksm on`, root once) | The kernel merges identical memory pages across processes |
| Per-device cap (`x86sim limits device NAME mem_max=2G`) + zram | Cold device memory goes to compressed swap instead of taking RAM from the desktop |
| No hub window | `x86sim screenshot`, `x86sim snapshot` (the screen as text) and `x86sim tap` work without the browser view |

## Plan for this laptop

1. **Free the machine** (nothing lost): close Brave and Firefox while a phone runs (~4 GB), zram, the unused 512 MB
   crash-kernel reservation, and the BIOS "UMA frame buffer size" at 512 MB if the BIOS offers it.
2. **Trim the phone**: `slim` for UI work on an app; `std` with the `minimal` preset and wallet off when the app needs
   system services; iPhone 11 or `fidelity fast`; one device; jetsam on; KSM.
3. **Measure** each step on this laptop (`x86sim limits`, the hub's memory per device) before going further.

## The bigger fix: no translation at all

Most of the per-process overhead is the arm64-to-x86-64 translator. Apple's iOS 27 simulator is arm64-only, but
Apple still offers some iOS 26 (and iOS 18) simulator runtimes in a **universal** variant with x86-64 code, for
Intel Macs (`xcodebuild -downloadPlatform iOS -architectureVariant universal`). On a Ryzen that code can run directly
under Darling, which was built to run x86-64 Mac programs. That is the original idea of this project in its purest
form: only the system-call mapper, no CPU mapping.

It would remove the translator's memory per process, the pre-translation step and most of the slowdown, at the cost
of testing on iOS 26 instead of 27. x86Sim does not do it today: its own stand-ins (SimFramebuffer, metalhostd,
libsimshim, ...) are built for arm64 only, its runtime download fetches the arm64 variant, and which 26.x builds still
come universal must be checked first. It is the most promising thing to build on top of x86Sim.

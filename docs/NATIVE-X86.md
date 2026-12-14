# Native x86-64 mode: what it would gain, what it would cost

"Native mode": run an **x86-64** iOS simulator runtime (the universal iOS 26 builds Apple made for Intel Macs) under
Darling, with no ARM-to-x86 translation. x86Sim today runs the **arm64** iOS 27.2 runtime through a translator
(libarm64jit, built on dynarmic).

Everything below is an **estimate** from how the two designs work and from x86Sim's own docs
(`docs/ARCHITECTURE.md`, `docs/PARITY.md`, December 2026). Nothing has been measured on this laptop yet. The
benchmark plan at the end is how we find out.

## Where translation costs memory (x86Sim's own design)

| Cost under translation | Size | Native mode |
|---|---|---|
| Each process's own translated code (code cache: the shared image + 384 MB reserved, never freed) | Tens to hundreds of MB per busy process, private | Gone: code runs from the shared dyld cache |
| Translated code is larger than the ARM code it came from; the pre-translated image covers 1.7 GB of a ~3 GB hot set | Shared file pages, plus JIT for the rest | The original x86 code, shared by every process |
| A dynarmic JIT per thread, plus an 8 MB guest stack per thread (pages that are touched) | Some MB per thread, hundreds of threads | Normal thread stacks only |
| x86Sim's note: "every process carries a few hundred MB under the JIT" (`usernotificationsd`: ~400–450 MB RSS) | ~0.9 GB PSS for an idle phone | Estimate: **~0.3–0.5 GB** for an idle phone |

The same parts of iOS still run (117 programs on the default boot), so the boot profile and feature sets still
matter in native mode.

## Where translation costs speed

| Work | Translated (today) | Native mode (estimate) | Why |
|---|---|---|---|
| App logic, Swift, parsing, image processing | Slower | **~2–5× faster than today** | No translated code: x86 has 16 registers against ARM's 31, flags, indirect-branch lookups; the Ryzen 5600H has no AVX-512, which the translator uses when present |
| JavaScript (React Native's Hermes/JSC, web views) | x86Sim measured 0.1–0.5× a Mac mini | **Largest gain, up to ~5–10×** | Today the JS engine's own JIT output is translated a second time |
| Drawing, animations, scrolling (GPU) | ≈1.0× a Mac mini for web rendering | **About the same** | Both use Metal-to-Vulkan on the GPU |
| Boot to home screen | ~14 s (developers' machine) | Estimate: **faster, not dramatically** | Darling's system-call and Mach-message work stays |
| First run after install or update | Waits for, or runs while, pre-translation builds the image | **No pre-translation step** | Nothing to translate |
| App launch after a new build | The new executable runs on the JIT until it is pre-translated | **Faster** | No warm-up |
| Frame delivery to the window | Frame ring then the hub (a browser) | **The same** | Unrelated to translation: a native viewer window would cut it |

What stays slow in both: Darling's message round trips through `darlingserver`, the frame copy to the hub, and RAM
pressure. On 6.1 GB, swapping hurts more than translation does.

## Doubts to settle first

1. **iOS 26 is the end of the line.** Apple's iOS 27 simulator is arm64-only, so native mode tests on iOS 26 at
   most. iOS 27-only features still need x86Sim's translated path (or a Mac). Also unverified: which 26.x runtimes
   Apple still serves as universal, and whether they can be downloaded without a Mac.
2. **The app must be built for x86-64.** Its build has to include `x86_64-apple-ios-simulator`. Every binary
   library (`.xcframework`, CocoaPods, Swift packages that ship binaries) needs an x86-64 simulator slice too, and
   many dropped it once Apple stopped making Intel Macs. That one library could block the whole app.
3. **x86Sim's own parts are arm64-only.** SimFramebuffer, indigohid, simaudio, metalhostd, libsimshim and others are
   built for arm64. Each needs an x86-64 build, or it has to be replaced.
4. **The debugger has to change.** Today LLDB talks to a GDB stub inside the translator. Native processes need
   debugserver, or a stub in Darling, to work under Darling.
5. **Graphics on the x86 runtime.** The Intel-Mac simulator's Metal path has to work through the same
   Metal-to-Vulkan layer (`metalhostd`/`mtlvk`). Unproven.
6. **Licence.** Same position as x86Sim: Apple's simulator files used off a Mac.

## Extras

- **Use both.** Native mode for the fast everyday edit-run-debug loop on iOS 26; x86Sim's translated iOS 27 for a
  final check before release.
- **Native viewer window.** Show the phone in a Vulkan or Wayland window instead of the browser hub: less input
  delay in both modes.
- **Hot reload.** Flutter and React Native hot reload skip most rebuilds and relaunches. It is the largest speed
  gain you will feel, whichever mode runs.
- **More RAM.** 16 GB removes swapping, which is the main source of stutter on this laptop in either mode.

## Benchmark plan (measure before building)

Run the same steps on x86Sim now, and on native mode once a prototype exists:

| Measure | How |
|---|---|
| Boot to home screen | `time (x86sim start NAME && x86sim --phone NAME wait home)` |
| Idle memory | PSS summed over the device's processes (`smem`, or the hub's memory per device), 2 minutes after boot |
| App launch | Time from `x86sim launch` to the first frame |
| Frame rate while scrolling | `x86sim ctl fpsmeter` |
| CPU | A small benchmark app (Swift loop, JSON parse, JS loop) |

Step 1 of a native prototype: find a universal iOS 26 runtime and run one x86-64 iOS command-line binary
(`dyld_sim` + libSystem) under Darling. If that works, the rest is engineering. If it doesn't, we have learned that
cheaply.

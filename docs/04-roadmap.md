# Roadmap: toward a first-class Android-hosted Blood experience

Ordered by value for a phone-first workflow. Items map to findings in
[`03-self-hosting-the-compiler.md`](03-self-hosting-the-compiler.md).

> **Progress (December 2026):** an experimental patch
> ([`patches/blood-android-host.patch`](../patches/blood-android-host.patch))
> implements the Bionic link fixes, `std.os.bionic()`, Android host target
> detection, `android-arm64` toolchain/update keys, and arch-aware NDK host
> tags. The compiler builds for `android-arm64` and runs under an Android 14
> Bionic userland in QEMU (see
> [`05-compiler-port-log.md`](05-compiler-port-log.md)). First physical Termux
> run confirmed `--version` and `host aarch64-unknown-linux-android28`; it also
> exposed Bionic `faccessat(AT_EACCESS)` and hardcoded-`/tmp` cache bugs, fixed
> in the patch and in release `exp2`. On the physical Termux device, `exp2`
> also built and ran a 17.8 KiB ARM64 Android executable with Termux Clang
> (`BLOOD_CC=$PREFIX/bin/clang`), sealed its own std-store on-device, and then
> checked, built (123.2 KiB), and ran the std-using `hello-android` example on
> the phone; `blood test --engine vm` passed on-device (`1 passed`); and
> `examples/jni-smoke/` built a valid ARM64 `libandroid_smoke.so` on-device
> with the expected exported symbols. The cache-lease/prune warnings were
> traced to Android's `0711` `/data/data` ancestor and unreadable `/`, and
> fixed with an `O_PATH` fallback (root + children) plus an explicit-`match`
> lease retry in `exp5` (confirmed on the phone: no cache warnings,
> `~/.cache/blood/objs/` populated, `hello-android` built and ran). Still open:
> release CI/asset and installer support, API-level targeting, APK packaging,
> and an on-device UI.

## 1. Make Blood aware of Android as a host

**Status:** host detection (`std.os.bionic()` → `ANDROID_ARM64`), `android-arm64`
toolchain/update keys, and arch-aware NDK host-tag discovery are done in the
patch. An experimental `android-arm64` compiler asset is published as a
pre-release in this repo. Still open: upstream release CI/archive,
installer/self-update recognition on Android, and upstreaming the patch.

- Give the compiler a way to distinguish an Android/Bionic host (or at minimum
  default the host target to `ANDROID_ARM64` when built for Android) so native
  builds emit Android output instead of glibc `linux-arm64`.
- Add an `android-arm64` compiler release asset (with `std-store`) and teach
  `toolchain/manage.blood`, self-update, and `tools/install/install.sh` about
  Android/Termux hosts (for example `$PREFIX` or `uname -o` detection).
- Add CI that cross-builds `blood.drive.main --target android-arm64` and runs
  smoke tests on an ARM64 Android emulator or Termux environment.

## 2. Fix the Bionic link/runtime gaps

**Status:** the four missing-symbol gaps are fixed via `dlsym` indirection;
Bionic `faccessat(AT_EACCESS)`, missing `/tmp`, and execute-only-path cache
verification are fixed and verified on a physical Termux phone. Still open:
real API-level targeting (`android<N>` still canonicalizes to API 28) and
upstream tests/CI for these paths.

- Port or gate the four missing symbols:
  - `copy_file_range`: gate the fast path on Android API level, keep the staged
    copy fallback.
  - `getloadavg`: read `/proc/loadavg` on Bionic.
  - `memfd_create`: target-gate the dev-x64 arena on non-x86-64, or use the raw
    syscall behind the existing Android syscall gate.
  - `dlinfo`: use `dl_iterate_phdr` (or skip in-process libLLVM probing on
    Android).
- Make `android<N>` actually carry the API level into the canonical triple and
  linker stub selection; it currently always links as API 28.
- Verify compiler runtime behaviour on-device: caches under app/Termux home,
  process spawning, terminals, VM test engine, native test engine, network.

## 3. Close the on-device build loop

**Status:** on a physical Termux phone, `BLOOD_CC=$PREFIX/bin/clang` builds
standalone executables and a `cdylib`, and `build --std-store` seals a matching
std-store on-device. Still open: APK packaging (manifest/signing or a pure-Blood
packager), NDK r31 arm64 host validation, and the app-sandbox execution story.

- **Toolchain:** make NDK discovery arch-aware (`linux-arm64` prebuilt tag) so
  NDK r31+ arm64 host archives work; alternatively bundle a minimal link kit
  (aarch64 `ld.lld`, API sysroot, crt objects). Enable direct-`ld.lld` linking
  for pure-Blood Android builds to remove the Clang dependency for the common
  case.
- **APK packaging:** add `blood new --android` (pre-wired `pkg/ui/android`
  host sources) and `blood build --emit apk` or a `blood android package` step.
  A pure-Blood minimal packager (zip + prebuilt binary manifest template + v2
  signature via existing zip/crypto packages) would avoid depending on x86-64
  Android build-tools on the phone; shelling out to SDK tools on a workstation
  is the simpler first version.
- **Sandbox-aware execution:** decide the story for app-sandboxed builds —
  bundled toolchain-as-native-libs, a build service/VM, or first-class
  Termux/Linux Terminal support with no external exec from writable app data.

## 4. On-device editor/IDE

**Status:** not started beyond using `blood lsp` with existing editors in
Termux; see the steps below for the target experience.

- Short term: `blood lsp` plus Neovim/Helix inside Termux or the Debian VM;
  upstream already ships Neovim/Zed/Sublime/TextMate/tree-sitter support.
- Ambitious path: a Blood-native mobile IDE using `pkg/ui` + `ui.android`
  (Vulkan renderer, JNI text/IME, native text editing, clipboard already
  implemented) with live diagnostics from the compiler query API/LSP,
  `blood test --engine vm` feedback (no Clang required), terminal panes via
  `pkg/terminal`/`tui`/`vt`/`pty`, and one-tap APK build/install.

## 5. Docs and community

**Status:** this repository's docs are current, with a verified step-by-step
quickstart ([`07-quickstart-termux.md`](07-quickstart-termux.md)) and an
automated setup script ([`scripts/termux-setup.sh`](../scripts/termux-setup.sh)).
Still open: an upstream `blood guide android` topic and broader community
hardware reports.

- Add a `blood guide android` topic covering host cross-compilation, on-device
  setups (Linux Terminal VM, Termux + proot), NDK/toolchain requirements, and
  APK packaging.
- Keep this repo updated with verified on-device results, phone/SoC notes
  (without device serials or personal data), and known limitations.

## Phone hardware guidance

- **CPU:** ARM64 with Armv8.2 dotprod and LSE atomics for the prebuilt compiler
  (modern flagship/mid-range chips; Tensor G5 and recent Snapdragon/Exynos/
  Dimensity qualify).
- **RAM:** 12 GB minimum for heavy work, 16 GB comfortable. Measured peak RSS
  for cross-building the Blood compiler: ~7.2 GB. The Android 16 Linux
  Terminal VM is reported capped around 4 GB, so use Termux/proot or a remote
  host for self-hosting.
- **Storage:** 256 GB+; NDK ~2.2 GB extracted plus VM image/caches.
- **Thermals/battery:** sustained LLVM compiles throttle quickly; keep on
  charger (bypass/charge limit where available), use a case/fan, and prefer
  `--dev` builds and the compiler cache.
- **Ergonomics:** external keyboard plus USB-C display/desktop mode (or
  Termux:X11). A hybrid setup — phone as editor/agent/terminal, workstation
  or CI for heavy builds over SSH — is the most reliable "powerhouse" today.

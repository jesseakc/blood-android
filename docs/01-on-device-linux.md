# Running Blood on the phone itself

Upstream Blood `v0.0.23` runs on macOS arm64, Linux x86-64-v3, Linux arm64
(glibc), and experimental Windows x86-64. Android is not yet an upstream host.

There are three practical ways to run Blood on an Android phone:

| Route | What runs | Status in this repo |
| --- | --- | --- |
| **C — Termux directly (Bionic)** | Patched `android-arm64` Blood compiler + Termux Clang | **Verified on a physical phone**; start with [`07-quickstart-termux.md`](07-quickstart-termux.md) |
| A — Android 16+ Linux Terminal (Debian VM) | Upstream glibc `linux-arm64` Blood release | Documented; not re-verified by maintainers on hardware |
| B — Termux + `proot-distro` Ubuntu | Upstream glibc `linux-arm64` Blood release | Documented; not re-verified by maintainers on hardware |

## Route C — Termux directly on Android (recommended, verified)

This is the route this repository's compiler port was built and tested for.
See [`05-compiler-port-log.md`](05-compiler-port-log.md) for the port details
and [`07-quickstart-termux.md`](07-quickstart-termux.md) for the full
step-by-step commands (or run `scripts/termux-setup.sh` from a clone of this
repository).

In short, on an ARM64 phone in Termux:

```sh
pkg install -y curl clang lld
# download the exp5 android-arm64 compiler asset from this repo's Releases page
# verify SHA-256, mark executable, then:
BLOOD_CC=$PREFIX/bin/clang BLOOD_STD_STORE=0 ./blood-0.0.23-android-arm64 check   # in a std-free example
BLOOD_CC=$PREFIX/bin/clang ./blood-0.0.23-android-arm64 build --std-store ~/blood-lab/std-store-sealed
# from a matching Blood source checkout, then check/build/run/test with BLOOD_STD_STORE set
```

What works on the physical phone with release `exp5`:

- native execution on Bionic (`host aarch64-unknown-linux-android28`)
- `blood check` (clean), VM tests (`blood test --engine vm` → `1 passed`)
- `blood build` to a runnable standalone Android ARM64 executable
- on-device sealed std-store (sealed by the exact compiler binary)
- `blood build --emit cdylib --target android-arm64` producing
  `libandroid_smoke.so` with `ANativeActivity_onCreate`, `JNI_OnLoad`, and
  Blood `@export` symbols
- object cache under `~/.cache/blood/objs` without warnings (fixed in `exp5`)

Requirements and caveats:

- ARM64 phone; Termux from F-Droid/GitHub.
- The compiler patch is experimental and lives in
  [`patches/blood-android-host.patch`](../patches/blood-android-host.patch); it
  is not upstreamed.
- A std-store is not bundled. `blood build --std-store DIR` must be run once
  per compiler binary on the phone (needs Termux Clang, covered in the
  quickstart). A std-store sealed by a different compiler binary is refused.
- No APK packaging yet; the `cdylib` output is ready to package but the APK
  step is on the roadmap.

## Route A — Android 16+ Linux Terminal (Debian VM)

Recent Pixel phones (Android 16 and later; feature appeared in Android 15 QPR2
betas / the March 2025 Pixel Drop) can run a Debian arm64 virtual machine via
the Android Virtualization Framework.

Enable it:

1. Settings → About phone → tap *Build number* seven times.
2. Settings → System → Developer options → **Linux development environment** →
   enable the Linux terminal.
3. Open the **Terminal** app. First launch downloads a Debian image
   (roughly 500–600 MB); you end up logged in as user `droid`.

Inside the VM you have real glibc Debian, `apt`, and a normal process model
(no root on the phone needed).

```sh
sudo apt update && sudo apt install -y clang lld git curl ca-certificates
mkdir -p ~/.local/blood
curl -fsSL -o /tmp/blood.tar.gz \
  https://github.com/anomalyco/blood/releases/download/v0.0.23/blood-0.0.23-linux-arm64.tar.gz
tar -xzf /tmp/blood.tar.gz -C ~/.local/blood
export PATH="$HOME/.local/blood:$PATH"
blood --version
```

Keep `blood` and its `std-store/` directory together; the archive extracts
both at its root.

### Known limits

- Reports put the VM memory cap around **4 GB**, and the VM can be stopped by
  Android under memory pressure. Blood app projects and VM-interpreted tests
  fit; self-hosting the Blood compiler (measured ~7.2 GB peak RSS on a desktop)
  does not.
- The feature is still labelled experimental; behaviour and menu locations
  vary by Android release/OEM.
- Storage is dynamically sized on Android 16 (an earlier 16 GB cap was
  removed).
- GPU acceleration for graphical Linux apps inside the VM arrived on recent
  Pixel devices with Android 16 QPR2 (software rendering elsewhere), per
  community reports.
- This route uses the upstream glibc `linux-arm64` compiler, which does not
  include the `android-arm64` host fix in this repo. For cross-building
  Android-target output from the VM, NDK r31-beta1's Linux arm64 host archive
  supplies a `linux-arm64` prebuilt directory; the Blood patch makes discovery
  arch-aware, but this VM flow has not been run end to end by maintainers.

## Route B — Termux + proot-distro (glibc, uses the whole phone RAM)

Termux runs an unrooted terminal environment directly on Android's Bionic libc.
Because upstream's prebuilt Linux compiler expects glibc 2.27+, run it inside a
glibc distro with `proot-distro`.

Install Termux from F-Droid or the Termux GitHub releases. Then:

```sh
pkg update && pkg install -y proot-distro
proot-distro install ubuntu
proot-distro login ubuntu
```

Inside the Ubuntu shell:

```sh
apt update && apt install -y clang lld git curl ca-certificates
mkdir -p ~/.local/blood
curl -fsSL -o /tmp/blood.tar.gz \
  https://github.com/anomalyco/blood/releases/download/v0.0.23/blood-0.0.23-linux-arm64.tar.gz
tar -xzf /tmp/blood.tar.gz -C ~/.local/blood
export PATH="$HOME/.local/blood:$PATH"
blood --version
```

Use Termux's own shell only for launching `proot-distro`; do not try to run the
glibc `blood` binary directly under Termux/Bionic.

### Why this route for heavy work

- Uses the phone's full RAM (12–16 GB on current flagships) and storage, unlike
  the 4 GB VM cap of Route A.
- Can run large test suites and multi-file builds.
- `proot` uses `ptrace` to virtualize syscalls; CPU-bound work is close to
  native, syscall-heavy work has some overhead.

### Caveats

- The prebuilt `blood-0.0.23-linux-arm64` compiler is built for **Armv8.2 with
  dot product and LSE atomics**. Modern flagship/mid-range ARM64 chips have
  these; older ARMv8.0 phones may need a from-source compiler built with
  `BLOOD_CPU=generic` (that variable only affects programs you build, not the
  prebuilt compiler itself).
- Blood gates raw `io_uring`, `membarrier`, and `statx` syscalls on Android by
  detecting Bionic's `android_set_abort_message` symbol in `libc.so`. A glibc
  binary under proot does not look like Bionic, so it may probe those raw
  syscalls on an Android kernel/seccomp filter. Modern Android (API 29/30+)
  allows `membarrier`/`statx`; `io_uring` is typically blocked for apps and is
  only used by opt-in HTTP server paths.
- Do **not** run the upstream `install.sh` inside Termux: it maps
  `Linux aarch64` to the glibc `linux-arm64` archive, which cannot start on
  Bionic. Use it only inside the Debian VM/Ubuntu proot shell, or install
  manually as above.

## Toolchain while on-device

- `blood check`, `blood lint`, `blood map`, `blood show`, `blood lsp` need no C
  compiler.
- `blood test --engine vm` interprets tests and works with **no Clang**
  (verified on a physical phone).
- `blood test` (native engine), `blood run`, and `blood build` need Clang 16+.
  - Route C (Termux Bionic): `pkg install -y clang lld`, then set
    `BLOOD_CC=$PREFIX/bin/clang`. Verified with Termux Clang 21.1.8 / LLD
    21.1.8 / ndk-sysroot 29. Blood does not need an NDK directory layout when
    `BLOOD_CC` is set. Termux's Clang/ndk-sysroot writes Android 30 platform
    notes even though Blood targets `android28`.
  - Route A/B (glibc): install `clang` and `lld` from apt. For
    `--target android-arm64` from an arm64 Linux host, NDK r31-beta1 is the
    first NDK with a `linux-arm64` host archive (stable r28c–r30 are x86-64
    host only).
- Packaging a built `cdylib` into an APK is not implemented in Blood yet; see
  [`04-roadmap.md`](04-roadmap.md).

## Editing on the phone

- `blood lsp` provides editor integration; upstream `editors/` has Neovim,
  Zed, Sublime, TextMate, and tree-sitter support. Neovim/Helix in Termux or
  the Debian VM is the lightest setup.
- External keyboard and a USB-C display/desktop mode (or Termux:X11) make a
  big usability difference.
- Keep the phone charging (bypass/charge limit if available) and cool during
  long compiles; sustained LLVM work throttles on phones.

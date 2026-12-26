# Running Blood on the phone itself

The Blood compiler runs on macOS arm64, Linux x86-64-v3, Linux arm64 (glibc),
and experimental Windows x86-64. Android itself is **not yet a supported host**
(see [`03-self-hosting-the-compiler.md`](03-self-hosting-the-compiler.md)).
Until that lands, the practical way to run Blood on a phone is to put a Linux
arm64 userland on it.

There are two realistic routes.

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

> On-device steps in this section have not been re-verified by this repo's
> maintainers on physical hardware yet.

## Route B — Termux + proot-distro (uses the whole phone RAM)

Termux runs an unrooted terminal environment directly on Android's Bionic libc.
Because Blood's prebuilt Linux compiler expects glibc 2.27+, run it inside a
glibc distro with `proot-distro`.

Install Termux from F-Droid or the Termux GitHub releases (the Play Store build
is historically stale). Then:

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
- Can run the self-hosted compiler, large test suites, and multi-file builds.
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
  only used by opt-in HTTP server paths. Report issues if you hit them.
- Do **not** run the upstream `install.sh` inside Termux: it maps
  `Linux aarch64` to the glibc `linux-arm64` archive, which cannot start on
  Bionic. Use it only inside the Debian VM/Ubuntu proot shell, or install
  manually as above.

## Toolchain while on-device

- `blood check`, `blood lint`, `blood map`, `blood show`, `blood lsp` need no C
  compiler.
- `blood test --engine vm` interprets tests and works with **no Clang** (verified
  on a host with Clang absent).
- `blood test` (native engine), `blood run`, and `blood build` need Clang 16+.
  In the Debian VM / proot Ubuntu install `clang` and `lld` from apt.
- Producing an **Android-target** `.so` on the phone is the roughest edge
  today: stable Android NDKs (r28c–r30) ship Linux x86-64 host tools only; NDK
  r31-beta1 adds a Linux arm64 host archive. Blood's NDK discovery also assumes
  a `linux-x86_64` prebuilt directory on any Linux host (see
  [`03-self-hosting-the-compiler.md`](03-self-hosting-the-compiler.md)). Until
  that is fixed, build Android `.so`/APK artifacts on a PC or CI and use the
  phone for editing, checking, VM tests, and Linux-arm64 native runs.

## Editing on the phone

- `blood lsp` provides editor integration; upstream `editors/` has Neovim,
  Zed, Sublime, TextMate, and tree-sitter support. Neovim/Helix in Termux or
  the Debian VM is the lightest setup.
- External keyboard and a USB-C display/desktop mode (or Termux:X11) make a
  big usability difference.
- Keep the phone charging (bypass/charge limit if available) and cool during
  long compiles; sustained LLVM work throttles on phones.

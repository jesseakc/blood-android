# Self-hosting the Blood compiler on Android: what we found

Question: can the Blood compiler itself (`blood.drive.main` from the Blood
source checkout) be built as a native `android-arm64` executable?

> **Update (December 2026):** the four link gaps and the host-identity/NDK-host
> issues below now have an experimental fix in
> [`patches/blood-android-host.patch`](../patches/blood-android-host.patch).
> The patched compiler builds and runs under an Android 14 Bionic userland in
> QEMU. See [`05-compiler-port-log.md`](05-compiler-port-log.md) for what
> changed and what remains unverified. The findings below are kept as the
> original problem statement.

Experiment (Blood dev branch as of December 2026, host Linux x86-64,
NDK r28c, `blood v0.0.23`):

```sh
blood build blood.drive.main --target android-arm64 -o blood-android
```

## Result

Every Blood module compiled for the target. The build spent roughly 7.2 GB
peak RSS and ~2–3 minutes on a 12-core desktop, then failed in the **final
link** with exactly four undefined symbols from Bionic:

```text
ld.lld: error: undefined symbol: copy_file_range
ld.lld: error: undefined symbol: getloadavg
ld.lld: error: undefined symbol: dlinfo
ld.lld: error: undefined symbol: memfd_create
```

Where they come from in the tree:

| Symbol | Used by | Android/Bionic status |
| --- | --- | --- |
| `copy_file_range` | `std.sys.fs.os` copy fast path (`std.os.copy_file_range_all`) | Bionic stub first appears at **API 34** (`LIBC_U`) |
| `getloadavg` | `std.perf.host_loadavg_1m` | Bionic from **API 30** (`LIBC_Q`) |
| `memfd_create` | `compiler/dev_x64/arena` (memfd-backed arena) | Bionic from **API 30** (`LIBC_R`) |
| `dlinfo` | `compiler/emit/libllvm/os` (finds a loaded libLLVM's link map) | **Never in Bionic** (glibc extension) |

The API-level check was done against NDK r28c's per-API `libc.so` stubs with
`llvm-nm -D --defined-only`.

## API 34 does not help yet

Trying `--target aarch64-unknown-linux-android34` still failed on the same four
symbols. Two reasons:

1. Blood's canonical Android triple is always `aarch64-unknown-linux-android28`
   (`TARGET_PROFILES` in `compiler/codegen/target_profile.blood`). The API
   number from the triple is validated by `triple_is_android_env` but not
   carried into the profile/triple used for codegen and linking. A hello-world
   built with `android34` still reports "for Android 28" in `file`.
2. `dlinfo` is absent from Bionic at every API level anyway.

So even at API 34, at least `dlinfo` needs a Bionic path (for example
`dl_iterate_phdr`-based lookup) or the libLLVM loader path must be skipped on
Android.

## Other gaps between "it links" and "it is a supported host"

These are the Android-host assumptions found in the compiler source.

### 1. Android is folded into Linux as a host OS

- `std.os.Os` has only `Linux`, `MacOs`, `Windows`, `Wasm`.
  `TargetProfile.os_tag` deliberately maps Android to tag `0` (Linux),
  matching how the Apple platforms share the Darwin tag.
- `compiler/drive_core/host.blood`: `host_target_of(cpu, .Linux)` returns
  `LINUX_ARM64` for AArch64. A compiler binary built for Bionic therefore
  thinks its host is **glibc Linux arm64**: default native builds emit
  `aarch64-unknown-linux-gnu` output and look for a GNU toolchain.
- `compiler/drive_core/toolchain/manage.blood` maps host platforms only to
  `macos-arm64`, `linux-x86_64`, or `linux-arm64`. On Android it would pick the
  glibc `linux-arm64` release/self-update archive.
- `tools/install/install.sh` detects `Linux aarch64` and downloads
  `linux-arm64`; there is no Android/Termux detection (e.g. `$PREFIX`,
  `uname -o`).
- Releases currently publish `linux-arm64` (131 MB), `linux-x86_64`,
  `macos-arm64`, and `windows-x86_64` archives — no `android-arm64` asset.

A stopgap exists: `BLOOD_NATIVE_TARGET=android-arm64` overrides the host target
(`try_host_target`). It makes default builds target Android, but physical-host
comparisons (native test runs, cache/target identity) still see the wrong
physical host.

### 2. NDK discovery assumes an x86-64 host

- `compiler/drive_core/toolchain/android_ndk.blood`: `android_ndk_host_tag`
  returns `"linux-x86_64"` for every Linux host, regardless of CPU
  architecture. NDK r31-beta1 now ships a `linux-arm64` host archive, but the
  lookup would not use its prebuilt directory.
- The default SDK lookup is `$HOME/Android/Sdk`, which is a desktop layout;
  Android/Termux environments don't use it, so `ANDROID_NDK_HOME` is needed.
- Stable NDKs (r28c, r29, r30) only ship Linux x86-64 host tools; Linux arm64
  host support is in NDK r31-beta1.
- Direct-`ld.lld` linking is disabled for Android
  (`compiler/drive_core/toolchain/direct_ld.blood`:
  `Elf => !target.is_android() && ...`), so Android links always go through
  Clang. Enabling direct lld for pure-Blood Android builds would reduce the
  on-device toolchain requirement to a single `ld.lld` binary plus sysroot.

### 3. Bionic syscall gating only activates when Bionic is detected

`std.sys.poll.backend` gates raw `io_uring`, `membarrier`, and `statx`
syscalls only when `libc.so` exports the Bionic marker
`android_set_abort_message`. A glibc Blood binary running under proot on an
Android kernel bypasses that gate and probes the raw syscalls. It works on
modern Android for `membarrier`/`statx`, but `io_uring` is typically blocked
for Android apps and should have an explicit env override or kernel-side
detection.

### 4. No APK packaging pipeline

`pkg/ui/android/README.md` documents a complete C23 `NativeActivity`/Vulkan
host, but stops at producing `libapp.so`. Nothing in the repo builds an APK:
you copy six C host sources and headers into the app package, list them in
`ffi.common.c_sources`, then wire `aapt2`/Gradle/`apksigner` yourself.
`blood new` has no Android template, and there is no `blood build --emit apk`.

### 5. Android app sandbox blocks the usual exec model

`blood build`, native `blood test`, and `blood run` spawn `clang`/`ld.lld` and
compiled test binaries. Apps targeting API 29+ may not execute binaries from
their writable data directory (W^X), so a normal Play-style Android app cannot
host that workflow from app storage. Termux (targets API 28) and the Android
16 Linux Terminal VM can. Alternatives for an app: ship toolchain binaries as
native libs in the read-only APK lib directory, use the in-process/VM paths
(`blood check`, `lint`, `lsp`, `blood test --engine vm`), or run builds in a
service/VM.

### 6. Runtime behaviour is still unverified

The experiment only reached the link step. Even with the four symbols fixed,
the compiler's runtime paths (store cache locations, process spawning,
terminal detection, `dlinfo`/libLLVM loading, `blood test` native engine under
Bionic, network/DNS, sqlite/db layer) need a real on-device or emulator test
pass.

## What this means

The porting surface is small and concrete: four libc shims/gates, real
API-level targeting (or compile the compiler at API 30+/34), a host-Android
identity in `host_target_of` and release asset selection, arch-aware NDK
discovery (or a bundled minimal link kit), and on-device verification. None
of it is a rewrite of the compiler.

# Blood on Android

Notes, setup guides, and field findings for using an Android phone as a
[Blood](https://github.com/anomalyco/blood) development machine.

> **Status:** living document. Host cross-compilation for `android-arm64` is
> verified, and the patched Blood compiler runs natively on a physical Android
> phone in Termux (Bionic): `check`, `test --engine vm`, `build`/run, on-device
> std-store sealing, and `cdylib` builds all work. The glibc Linux Terminal VM
> and `proot-distro` routes are documented from upstream/platform behaviour and
> have not been re-run by maintainers on hardware. Corrections and PRs are
> welcome.
>
> **Prebuilt compiler:** experimental `android-arm64` binary in pre-release
> `v0.0.23-android-arm64-exp5` on the Releases page
> (SHA-256 `ea4f850f82e541481b5ec7233850771dae624ea0ee76802f005b0070b737e83e`);
> see [`docs/06-binary-release.md`](docs/06-binary-release.md).
> `exp2` fixed the cache-directory and `/tmp` issues found during the first
> physical Termux run of `exp1`; `exp5` adds the `O_PATH` fallback (root and
> child components) and explicit-match lease retry for the object-cache
> lease/prune warnings caused by Android's execute-only `/data/data` and
> unreadable `/`, and is confirmed warning-free on the physical phone.

## What's in here

| Doc | What it covers |
| --- | --- |
| [`docs/07-quickstart-termux.md`](docs/07-quickstart-termux.md) | **Step-by-step on-device quickstart** for Termux (verified path), with commands, expected outputs, and troubleshooting |
| [`scripts/termux-setup.sh`](scripts/termux-setup.sh) | Automated Termux setup: downloads/verifies the compiler, installs Clang, seals the std-store, builds and runs the examples |
| [`docs/01-on-device-linux.md`](docs/01-on-device-linux.md) | Running the Blood compiler on a phone: Termux (Bionic, verified), Android 16+ Linux Terminal Debian VM, and Termux + `proot-distro` |
| [`docs/02-cross-compiling-from-a-host.md`](docs/02-cross-compiling-from-a-host.md) | Building Android ARM64 `exe` and `cdylib` binaries with `--target android-arm64` and the Android NDK |
| [`docs/03-self-hosting-the-compiler.md`](docs/03-self-hosting-the-compiler.md) | What happened when we first cross-built the Blood compiler itself for Android, and the exact gaps found |
| [`docs/04-roadmap.md`](docs/04-roadmap.md) | What still needs to happen for a first-class Android-hosted Blood experience |
| [`docs/05-compiler-port-log.md`](docs/05-compiler-port-log.md) | The compiler port patch: what changed, smoke-test results under an Android 14 Bionic userland, and remaining gaps |
| [`docs/06-binary-release.md`](docs/06-binary-release.md) | Prebuilt experimental compiler binary: release asset, checksum, safety audit, and phone usage |
| [`patches/blood-android-host.patch`](patches/blood-android-host.patch) | Experimental upstream patch enabling the compiler to build and run for `android-arm64` |
| [`examples/hello-android/`](examples/hello-android/) | Minimal Android ARM64 `exe` package |
| [`examples/jni-smoke/`](examples/jni-smoke/) | Minimal `NativeActivity`/JNI `cdylib` smoke package |
| [`examples/mini-no-std/`](examples/mini-no-std/) | `std`-free package for checking a fresh compiler with `BLOOD_STD_STORE=0` |

## On-device quickstart (Termux)

On an ARM64 Android phone with Termux (from F-Droid/GitHub):

```sh
pkg install -y git
git clone <this-repository-url> ~/blood-android
cd ~/blood-android
sh scripts/termux-setup.sh
```

The script installs `clang`/`lld`/`curl`, downloads and SHA-256-verifies the
`exp5` compiler asset, smoke-tests a `std`-free package, downloads the matching
Blood source tarball, seals the std-store on-device, then checks, VM-tests,
builds, and runs `examples/hello-android`, and builds
`examples/jni-smoke/libandroid_smoke.so`.

Prefer doing it manually or want to understand every step? Follow
[`docs/07-quickstart-termux.md`](docs/07-quickstart-termux.md).

## Verified so far

Checked on a Linux x86-64 host with Blood `v0.0.23` and Android NDK r28c:

- `blood build <pkg>.main --target android-arm64 -o hello-android` produces an
  AArch64 PIE executable for Android API 28 (`/system/bin/linker64`, links only
  `libc.so` and `libdl.so`).
- `blood build <pkg> --emit cdylib --target android-arm64 -o libsmoke.so` produces
  an AArch64 `ET_DYN` shared object with a `SONAME`, 16 KiB `PT_LOAD` page
  alignment, and exported `ANativeActivity_onCreate`, `JNI_OnLoad`, and Blood
  `@export` symbols.
- `blood test --engine vm` runs tests with **no Clang toolchain installed**.
- Cross-building the Blood compiler itself (`blood.drive.main`) initially
  compiled every module for `android-arm64` and failed only at the final link,
  on four missing Bionic symbols. Details in
  [`docs/03-self-hosting-the-compiler.md`](docs/03-self-hosting-the-compiler.md).
- With [`patches/blood-android-host.patch`](patches/blood-android-host.patch),
  the compiler builds as a 44 MB AArch64 Android 28 PIE executable, runs under
  an Android 14 ARM64 Bionic userland in QEMU (`blood --version`,
  `blood check` on a minimal package without a test shim), and defaults its
  native target to `android-arm64`. Host tests for the changed areas pass.
  On a physical phone in Termux, the compiler runs natively (`--version`
  reports `host aarch64-unknown-linux-android28`), `exp2` reports `blood check`
  `clean` on a minimal package, and `blood build` defaults to `android-arm64`;
  the first device run found the `faccessat(AT_EACCESS)` and hardcoded-`/tmp`
  cache bugs, fixed in `exp2`. With Termux Clang (`BLOOD_CC=$PREFIX/bin/clang`)
  and a std-store sealed on-device, it checks, builds, and runs the std-using
  `hello-android` example on the phone (`hello from blood on android,
  fib(10) = 55`), `blood test --engine vm` passes on-device (`1 passed`), and
  `examples/jni-smoke/` builds a valid ARM64 `libandroid_smoke.so` (`SONAME`,
  `NEEDED libdl.so`/`libc.so`, exports `ANativeActivity_onCreate`,
  `JNI_OnLoad`, `android_smoke_add`) on-device. The two non-fatal
  cache-lease/prune warnings seen there were traced to Android's execute-only
  `/data/data` and the unreadable `/`, and fixed in `exp5` with an `O_PATH`
  fallback and explicit-match lease retry (confirmed on the phone: no cache
  warnings, `~/.cache/blood/objs/` populated); see
  [`docs/05-compiler-port-log.md`](docs/05-compiler-port-log.md).
- Windows and macOS hosts are untested here; the Blood docs list macOS arm64,
  Linux x86-64-v3, Linux arm64, and experimental Windows x86-64 hosts.

## Quick start (host cross-compilation)

```sh
# 1. Install the Android NDK (r28c shown). Blood auto-discovers
#    ~/Android/Sdk/ndk/<version>, or set ANDROID_NDK_HOME.
mkdir -p ~/Android/Sdk/ndk
curl -fsSL -o /tmp/android-ndk.zip \
  https://dl.google.com/android/repository/android-ndk-r28c-linux.zip
unzip -q /tmp/android-ndk.zip -d ~/Android/Sdk/ndk
mv ~/Android/Sdk/ndk/android-ndk-r28c ~/Android/Sdk/ndk/28.2.13676358   # dotted version dir

# 2. Build the example for Android
cd examples/hello-android
blood build android_hello.main --target android-arm64 -o hello-android
file hello-android
```

See [`docs/02-cross-compiling-from-a-host.md`](docs/02-cross-compiling-from-a-host.md)
for the shared-library flow and verification commands.

## Scope and privacy

This repo contains only technical notes, commands, and generic example code.
It intentionally contains no personal identifiers, credentials, API keys,
private project names, local home-directory paths, or device serials. Paths are
written as `~` or placeholders. See [`CONTRIBUTING.md`](CONTRIBUTING.md) before
adding content.

## License

MIT — see [`LICENSE`](LICENSE).

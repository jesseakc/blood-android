# Experimental compiler binary release

A prebuilt Android ARM64 compiler is published as a pre-release on this
repository's Releases page:

- Release tag: `v0.0.23-android-arm64-exp3` (supersedes `exp2` and `exp1`)
- Asset: `blood-0.0.23-android-arm64` (43,978,896 bytes)
- Checksum asset: `SHA256SUMS.txt`
- SHA-256: `8753955c475f6630822be736358dde09cf9c2d729f699071d6ae0320e55927f4`

`exp2` fixed the two Termux/Bionic bugs found by the first physical-device
test of `exp1`: Bionic `faccessat` rejecting `AT_EACCESS` with `EINVAL` (cache
directory validation fell back to `/tmp`), and `/tmp` being hardcoded for
private worker/lock directories even though Android has no `/tmp`.
`exp3` adds an `O_PATH` fallback in cache safe-root verification so
execute-only ancestors (`/data/data` is `0711` on Android) no longer cause the
object-cache lease and automatic-prune warnings; it was verified on a host with
an execute-only ancestor and is pending confirmation on the physical phone.
See
[`05-compiler-port-log.md`](05-compiler-port-log.md#field-notes-from-the-first-physical-termux-run).

## What it is

- ELF 64-bit LSB PIE, ARM aarch64, interpreter `/system/bin/linker64`,
  for Android 28, stripped.
- Needs `libm.so`, `libdl.so`, `libc.so` (Bionic).
- Built from Blood `dev` (reports `0.0.23`) with
  [`patches/blood-android-host.patch`](../patches/blood-android-host.patch)
  using Android NDK r28c (clang 19.0.1), via:

  ```sh
  blood build blood.drive.main --target android-arm64 -o blood-android
  ```

- License: Blood is MIT-licensed (Copyright (c) 2026 Anomaly; see the upstream
  Blood repository's LICENSE). This repository's docs and patch are MIT.

## Verified before publishing

- `exp1` was downloaded and run on a physical Android phone in Termux:
  SHA-256 matched and `--version` printed
  `host aarch64-unknown-linux-android28`.
- `exp2` runs under an Android 14 ARM64 Bionic userland (AOSP arm64 system
  image, QEMU user-mode + proot) **without a test shim**: fresh `HOME` cache
  created, `blood check` on [`examples/mini-no-std/`](../examples/mini-no-std/)
  with `BLOOD_STD_STORE=0` returned `ok: check`, and `blood build` without
  `--target` reported the Android NDK missing message.
- `exp2` was downloaded and run on the physical phone in Termux: SHA-256
  matched, `blood check` on the minimal package reported `clean` (4 ms), and
  `blood build` without `--target` reported the Android NDK missing message.
- With Termux Clang (`BLOOD_CC=$PREFIX/bin/clang`), `exp2` built `mini-bin`
  (17.8 KiB, ELF arm64 Android executable) on the phone, and the binary ran
  with exit code 0. Two non-fatal cache-lease/prune warnings were observed
  (details in [`05-compiler-port-log.md`](05-compiler-port-log.md)).
- A std-store sealed on the phone by `exp2` (`build --std-store`) was then used
  to `check` (clean, 5 ms), `build` (123.2 KiB `hello-android`, 5.91 s), and
  run the `examples/hello-android/` package on the phone:
  `hello from blood on android, fib(10) = 55`.
- `blood test --engine vm src/main_tests.blood` on the phone reported
  `1 passed`.
- `examples/jni-smoke/` built on the phone as `libandroid_smoke.so` (114.2 KiB,
  ELF arm64 shared object, `SONAME libandroid_smoke.so`, `NEEDED libdl.so` and
  `libc.so`) with Termux Clang and the on-device std-store; `llvm-nm` showed
  `ANativeActivity_onCreate`, `JNI_OnLoad`, and `android_smoke_add` exported.
- `exp3`: `O_PATH` cache fix verified on a Linux host with `BLOOD_CACHE_DIR`
  under an execute-only (`0111`) ancestor (same condition as `/data/data`):
  no warnings and `objs/` created. Not yet re-run on the physical phone.
- Downloading the release asset reproduces the same SHA-256.
- No `std-store` is bundled (see
  [`05-compiler-port-log.md`](05-compiler-port-log.md)).

## Safety audit of the binary

The artifact is built from the public source and patch in this repository (not
hand-edited). Before publishing it was checked with `strings`, `readelf -n`,
and `readelf -p .comment`:

- No usernames, home-directory paths, hostnames, email addresses, API keys,
  bearer tokens, passwords, SSH keys, or cloud credentials were found.
- The only absolute paths present are generic system paths compiled into Blood
  and Clang (for example `/tmp/`, `/var/tmp`, `/var/lib/dbus/machine-id`, and
  Xcode/clang lookup paths), plus public repository-relative source paths.
- The `.comment` section contains only NDK Clang/LLD version strings.
- No network credentials or per-user configuration are embedded.

Re-run the same scan yourself after downloading:

```sh
sha256sum -c SHA256SUMS.txt
file blood-0.0.23-android-arm64
readelf -h blood-0.0.23-android-arm64
strings blood-0.0.23-android-arm64 | grep -Ei 'api[_-]?key|bearer |password|/home/|/Users/'
```

## Running it on an Android phone (Termux / Bionic)

```sh
chmod +x blood-0.0.23-android-arm64
./blood-0.0.23-android-arm64 --version
# blood 0.0.23 (store vintage #ce5d0f30)

# std-free check without a sealed std-store:
# copy examples/mini-no-std/ to the phone, cd into it, then:
BLOOD_STD_STORE=0 ../blood-0.0.23-android-arm64 check
# ok: check

# On an Android host, build defaults to android-arm64; without an NDK it reports:
../blood-0.0.23-android-arm64 build
# error: no complete Android NDK found ...
```

On a glibc ARM64 Linux userland (for example the Android 16 Linux Terminal
Debian VM), use the upstream `linux-arm64` Blood release instead: this asset
targets Bionic.

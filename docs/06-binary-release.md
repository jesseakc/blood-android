# Experimental compiler binary release

A prebuilt Android ARM64 compiler is published as a pre-release on this
repository's Releases page:

- Release tag: `v0.0.23-android-arm64-exp5` (supersedes `exp4`..`exp1`)
- Asset: `blood-0.0.23-android-arm64` (43,978,960 bytes)
- Checksum asset: `SHA256SUMS.txt`
- SHA-256: `ea4f850f82e541481b5ec7233850771dae624ea0ee76802f005b0070b737e83e`

`exp2` fixed the two Termux/Bionic bugs found by the first physical-device
test of `exp1`: Bionic `faccessat` rejecting `AT_EACCESS` with `EINVAL` (cache
directory validation fell back to `/tmp`), and `/tmp` being hardcoded for
private worker/lock directories even though Android has no `/tmp`.
`exp3` added an `O_PATH` fallback for child components in cache safe-root
verification, but the phone still warned; a device probe showed `open("/",
O_RDONLY|O_DIRECTORY|...)` itself returns `EACCES` there. `exp4` added the
`O_PATH` fallback to the root open too (removing the prune warning), but the
object-cache lease still bailed out before creating `objs/`. A diagnostic build
with stage prints showed `ensure ok` / `open2 raw=4` / `dir_raw=4` with no
warnings once the lease retry used explicit `match` steps; `exp5` ships that
logic without debug prints and was confirmed on the physical phone: std-store
sealed (386 files), `hello-android` built in 5.81 s with no cache warnings,
ran correctly, and `~/.cache/blood/objs/` contained cached object files.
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
- `exp3`: `O_PATH` child fallback verified on a Linux host with
  `BLOOD_CACHE_DIR` under an execute-only (`0111`) ancestor (same condition as
  `/data/data`): no warnings and `objs/` created. On the physical phone it
  still warned because `open("/", O_RDONLY|...)` itself fails with `EACCES`.
- `exp4`: added the `O_PATH` fallback to the root open. A native probe on the
  physical phone confirmed the `O_PATH` walk from `/` through
  `data/data/com.termux/files/home/.cache/blood` all return valid fds; on
  device it removed the prune warning but the lease warning remained.
- `exp5`: explicit-`match` lease retry. A diagnostic build of the same logic
  ran on the phone with `DIAG validate ok`, `open1 raw=-1`, `ensure ok`,
  `open2 raw=4`, `dir_raw=4` and no cache warnings. The clean `exp5` binary was
  then confirmed on the phone: `build --std-store` sealed 386 source files,
  `hello-android` built in 5.81 s with **no cache warnings**, printed
  `hello from blood on android, fib(10) = 55`, and `~/.cache/blood/objs/`
  contained cached object files.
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

For the complete on-device flow (Termux Clang install, mini check, Blood
source checkout, std-store sealing, hello build/test/run, and the `cdylib`
example), follow [`07-quickstart-termux.md`](07-quickstart-termux.md) or run
[`scripts/termux-setup.sh`](../scripts/termux-setup.sh) from a clone of this
repository.

Minimal smoke test after downloading the asset:

```sh
chmod +x blood-0.0.23-android-arm64
./blood-0.0.23-android-arm64 --version
# blood 0.0.23 (store vintage #ce5d0f30)

# std-free check without a sealed std-store:
# copy examples/mini-no-std/ to the phone, cd into it, then:
BLOOD_STD_STORE=0 ../blood-0.0.23-android-arm64 check
# clean (4 ms on the verified phone)

# On an Android host, build defaults to android-arm64; without BLOOD_CC or an NDK:
../blood-0.0.23-android-arm64 build
# error: no complete Android NDK found ...
```

On a glibc ARM64 Linux userland (for example the Android 16 Linux Terminal
Debian VM), use the upstream `linux-arm64` Blood release instead: this asset
targets Bionic.

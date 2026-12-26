# Experimental compiler binary release

A prebuilt Android ARM64 compiler is published as a pre-release on this
repository's Releases page:

- Release tag: `v0.0.23-android-arm64-exp1`
- Asset: `blood-0.0.23-android-arm64` (43,976,784 bytes)
- Checksum asset: `SHA256SUMS.txt`
- SHA-256: `76622f795d9cc8fa2ebd343a198990c13cc29e6106a0ec558e86284aa5e601bc`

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

- Runs under an Android 14 ARM64 Bionic userland (AOSP arm64 system image,
  QEMU user-mode): `--version`, `blood check` on
  [`examples/mini-no-std/`](../examples/mini-no-std/) with `BLOOD_STD_STORE=0`,
  and default native target `android-arm64`.
- Downloading the release asset reproduces the same SHA-256.
- Not yet run on a physical phone; no `std-store` is bundled (see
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

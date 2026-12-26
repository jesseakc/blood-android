# Cross-compiling Blood programs for Android from a host

Blood `v0.0.23` supports `--target android-arm64`
(`aarch64-unknown-linux-android28`) for `exe`, `cdylib`, `dylib`, and `ir`
outputs. `staticlib` is not supported for Android.

## Prerequisites

- Blood `v0.0.23` on a supported host (verified here on Linux x86-64).
- Android NDK r28c (or another NDK that still ships API 28 crt objects).
- `file`, `readelf`, and the NDK's `llvm-nm` for inspection.

### Installing the NDK where Blood finds it

Blood looks for a complete NDK under `ANDROID_NDK_HOME`, `ANDROID_NDK_ROOT`,
`NDK_HOME`, then the newest dotted-version directory under
`$ANDROID_HOME/ndk`, `$ANDROID_SDK_ROOT/ndk`, or `~/Android/Sdk/ndk`.

```sh
mkdir -p ~/Android/Sdk/ndk
curl -fsSL -o /tmp/android-ndk-r28c-linux.zip \
  https://dl.google.com/android/repository/android-ndk-r28c-linux.zip
# Optional: verify against Google's repository manifest checksum
# SHA-1: a7b54a5de87fecd125a17d54f73c446199e72a64
sha1sum /tmp/android-ndk-r28c-linux.zip
unzip -q /tmp/android-ndk-r28c-linux.zip -d /tmp/ndk-extract
mv /tmp/ndk-extract/android-ndk-r28c ~/Android/Sdk/ndk/28.2.13676358
rm -rf /tmp/ndk-extract /tmp/android-ndk-r28c-linux.zip
```

The directory name must be a dotted numeric version (`28.2.13676358`) for the
SDK-relative lookup. Extracted size is about 2.2 GB.

A valid NDK needs, under `toolchains/llvm/prebuilt/<host-tag>/`:
`bin/clang`, `bin/ld.lld`, `sysroot/usr/include`, and
`sysroot/usr/lib/aarch64-linux-android/28/crtbegin_so.o`.

## Building a standalone executable

[`examples/hello-android/`](../examples/hello-android/) is a minimal package:

```sh
cd examples/hello-android
blood build android_hello.main --target android-arm64 -o hello-android
```

Observed result with Blood `v0.0.23` + NDK r28c (118,400 bytes):

```text
hello-android: ELF 64-bit LSB pie executable, ARM aarch64, version 1 (SYSV),
dynamically linked, interpreter /system/bin/linker64, for Android 28,
built by NDK r28c (13676358), stripped
```

Dynamic dependencies are `libdl.so` and `libc.so`. Blood syntax notes for the
example:

- `std.sys.Stdio.write_out` needs `std.sys.Stdio`; put the body in
  `provide { std.sys.Host } { ... }`.
- `write_out` fails with `std.sys.IoError`; handle it with
  `catch { std.sys.IoError { .. } => return 1 }` (or `?` in a failing function).
- `blood test --engine vm` runs `src/main_tests.blood` with no Clang installed.

## Building a JNI / NativeActivity shared library

[`examples/jni-smoke/`](../examples/jni-smoke/) pairs two C entry points with a
Blood export:

```sh
cd examples/jni-smoke
blood build android_smoke --emit cdylib --target android-arm64 -o libandroid_smoke.so
```

Observed result (100,872 bytes):

- `ELF 64-bit LSB shared object, ARM aarch64 ... for Android 28`.
- `SONAME libandroid_smoke.so`; needs `libdl.so`, `libc.so`.
- Every `PT_LOAD` segment has `p_align == 0x4000` (16 KiB pages, required for
  newer Android devices).
- Dynamic exports include `ANativeActivity_onCreate`, `JNI_OnLoad`, and the
  Blood function marked `@export("android_smoke_add")`.

The package manifest declares the C sources and exported symbols:

```blood
Package {
    name: "android_smoke"
    src: "src"
    ffi: .Some { value: Ffi {
        symbols: ["android_smoke_add"]
        common: Link { c_sources: ["src/android_entrypoints.c"], c_flags: ["-std=c23"] }
    } }
}
```

Verification commands:

```sh
file libandroid_smoke.so
readelf -d libandroid_smoke.so | grep -E 'SONAME|NEEDED'
readelf -lW libandroid_smoke.so | grep LOAD          # p_align column should read 0x4000
NDK_BIN=~/Android/Sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin
"$NDK_BIN/llvm-nm" -D --defined-only libandroid_smoke.so | grep -E 'ANativeActivity_onCreate|JNI_OnLoad|android_smoke_add'
```

## API levels

- `--target android-arm64` pins the canonical triple to
  `aarch64-unknown-linux-android28` (Android 9, API 28).
- The parser accepts `aarch64-unknown-linux-android<N>` for `N >= 28`, but as
  of Blood `v0.0.23` the API number is validated and then **dropped**: the
  linked output still reports "for Android 28" and the linker uses API 28
  stubs. This matters if you call libc functions added later (see
  [`03-self-hosting-the-compiler.md`](03-self-hosting-the-compiler.md)).
- `--target` short name `android34` is rejected; only the full triple form is
  parsed for non-default API numbers, and it still canonicalizes to API 28.

## Notes

- `--emit ir` still requires a host `clang` on `PATH` even when `--target
  android-arm64` is set; without it you get a "could not start clang" error.
  `exe`/`cdylib` Android builds use the NDK's Clang instead.
- A `NativeActivity` APK needs the library plus an `AndroidManifest.xml`.
  Blood does not build APKs itself; see
  [`04-roadmap.md`](04-roadmap.md) and the upstream
  `pkg/ui/android/README.md` for the C23 host sources and embedding contract.

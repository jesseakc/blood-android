# hello-android

Minimal Blood package that builds as an Android ARM64 standalone executable.

```sh
blood build android_hello.main --target android-arm64 -o hello-android
file hello-android
# ELF 64-bit LSB pie executable, ARM aarch64 ... interpreter /system/bin/linker64, for Android 28

# VM tests need no Clang:
blood test --engine vm src/main_tests.blood
```

Requires an Android NDK (API 28+) discovered via `ANDROID_NDK_HOME`,
`ANDROID_HOME`, or `~/Android/Sdk/ndk/<version>`. See
[`../../docs/02-cross-compiling-from-a-host.md`](../../docs/02-cross-compiling-from-a-host.md).

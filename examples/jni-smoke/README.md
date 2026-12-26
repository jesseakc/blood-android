# jni-smoke

Minimal Blood `cdylib` for Android ARM64 with C-defined `NativeActivity` and
JNI entry points plus one Blood export.

```sh
blood build android_smoke --emit cdylib --target android-arm64 -o libandroid_smoke.so
file libandroid_smoke.so
readelf -d libandroid_smoke.so | grep -E 'SONAME|NEEDED'
readelf -lW libandroid_smoke.so | grep LOAD      # p_align should be 0x4000
```

Requires an Android NDK (API 28+) discovered via `ANDROID_NDK_HOME`,
`ANDROID_HOME`, or `~/Android/Sdk/ndk/<version>`. See
[`../../docs/02-cross-compiling-from-a-host.md`](../../docs/02-cross-compiling-from-a-host.md).

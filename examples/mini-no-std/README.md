# mini-no-std

Smallest package used to smoke-test a freshly built Blood compiler without a
sealed `std-store`. It references no `std` names, so it checks with
`BLOOD_STD_STORE=0`:

```sh
BLOOD_STD_STORE=0 blood check
# ok: check
```

Building it still needs a C/Android toolchain for the compiler's native target
(an NDK for `android-arm64`), so on an Android host `blood build` without
`--target` answers with the Android NDK missing message. See
[`../../docs/05-compiler-port-log.md`](../../docs/05-compiler-port-log.md).

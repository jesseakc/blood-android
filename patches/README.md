# Patches

Experimental patches against the upstream [Blood](https://github.com/anomalyco/blood)
checkout. They are not yet upstreamed.

## `blood-android-host.patch`

Allows `blood.drive.main` to build as a native `android-arm64` (Bionic)
compiler executable and makes the compiler treat a Bionic process as an
Android host (`ANDROID_ARM64` native target, `android-arm64` toolchain/update
keys, arch-aware NDK host tag). Also works around missing Bionic libc symbols
(`getloadavg`, `copy_file_range`, `memfd_create`, `dlinfo`), routes private
worker/lock directories through `$TMPDIR` on Android, lets Bionic's
`faccessat` reject/retry `AT_EACCESS` with flags `0`, adds an `O_PATH` fallback
for execute-only cache-path ancestors such as Android's `/data/data` and the
unreadable `/`, and uses explicit-match lease retry in
`open_objs_lease_dir_raw` so the on-device object cache works.

Developed against Blood `dev` (December 2026, reports version `0.0.23`).
Apply from the root of a Blood checkout on a new branch:

```sh
git am /path/to/blood-android-host.patch
# or: git apply /path/to/blood-android-host.patch
```

Build the Android compiler (with NDK r28c or another NDK containing API 28
crt objects installed):

```sh
blood build blood.drive.main --target android-arm64 -o blood-android
file blood-android
```

See [`../docs/05-compiler-port-log.md`](../docs/05-compiler-port-log.md) for
what was verified, remaining gaps, and how the runtime smoke test was done.

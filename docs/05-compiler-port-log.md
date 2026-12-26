# Compiler port log: building and running Blood on Android ARM64

**Status (December 2026):** an experimental patch now builds the Blood compiler
as a native `android-arm64` (Bionic) executable. It runs a real compiler
command inside an Android 14 ARM64 Bionic userland under QEMU user-mode on an
x86-64 host, and the first release binary has been run on a physical phone
in Termux (`blood --version` reported `host aarch64-unknown-linux-android28`).
The first on-device `blood check` exposed two more Bionic/Termux bugs
(`faccessat(AT_EACCESS)` and hardcoded `/tmp`); both are fixed in the patch
and in release `exp2`. `blood check` now succeeds in the QEMU Bionic
environment **without** any test shim, and on the physical phone in Termux
with `exp2` (output `clean`, 4 ms). `blood build` without `--target` on the
phone correctly defaults to `android-arm64` and reports the missing NDK. With
Termux Clang (`BLOOD_CC=$PREFIX/bin/clang`), the compiler has also **built and
run Android ARM64 executables on the physical phone**; a std-store sealed
on-device has been used to check, build, and run the std-using hello example,
VM tests pass, and `jni-smoke` builds a valid `cdylib`. `exp5` also confirmed
the cache-lease/prune fix on the phone (no warnings; `~/.cache/blood/objs/`
populated). See [Not yet verified](#not-yet-verified) for what is still open.

The patch is in [`patches/blood-android-host.patch`](../patches/blood-android-host.patch).
It was developed against a Blood `dev` checkout from December 2026 that
reports `blood 0.0.23` and sits in a local branch `android-host-support`.

## Result

```sh
blood build blood.drive.main --target android-arm64 -o blood-android
```

Before the patch this failed at the final link with four undefined Bionic
symbols (see [`03-self-hosting-the-compiler.md`](03-self-hosting-the-compiler.md)).
After the patch it succeeds:

```text
ok: built blood.drive.main -> blood-android
blood-android: ELF 64-bit LSB pie executable, ARM aarch64, version 1 (SYSV),
dynamically linked, interpreter /system/bin/linker64, for Android 28,
built by NDK r28c (13676358), stripped
```

- Size: about 44 MB.
- Dynamic dependencies: `libm.so`, `libdl.so`, `libc.so`.
- Host build of the patched compiler for Linux x86-64 also succeeds
  (`blood 0.0.23`), so the changes are not Android-only.

## What the patch changes

| File | Change |
| --- | --- |
| `std/os.blood` | New `std.os.bionic()` runtime probe: looks up Bionic's `android_set_abort_message` marker with `dlsym`. `false` on glibc/musl (including glibc userlands under proot or on an Android kernel). |
| `std/perf.blood` | `getloadavg` is resolved with `dlsym(RTLD_DEFAULT, ...)` and called through an `@indirect` op, so binaries never reference the symbol. Bionic only adds it at API 30; on older Bionic `host_loadavg_1m()` returns `None`. |
| `std/sys/fs/os.blood` | `copy_file_range` is resolved with `dlsym` and called indirectly. When absent (Bionic adds it at API 34, older glibc/musl may lack it), `copy_file_range_all` returns `None` and the existing staged-copy fallback runs. |
| `compiler/emit/libllvm/os.blood` | `dlinfo` is resolved with `dlsym` and called indirectly. Bionic never exports it; `libllvm_linux_handle_base` returns `None` there, so in-process libLLVM verification fails closed if ever attempted. |
| `compiler/dev_x64/arena.blood` | `memfd_create` is resolved via the existing `JitSys` `dlsym` symbol and called indirectly. The arena is x86-64-only anyway, so Android ARM64 only needed the link reference gone. |
| `compiler/drive_core/host.blood` | `physical_host_target()` returns `ANDROID_ARM64` when `std.os.target()` is `.Linux` and `std.os.bionic()` is true, instead of `LINUX_ARM64` (glibc). |
| `compiler/drive_core/toolchain/manage.blood` | `toolchain_host_platform()` maps a Bionic arm64 process to the future `android-arm64` release archive suffix instead of `linux-arm64`. |
| `compiler/drive_core/toolchain/update.blood` | `toolchain_update_exec_with_cpu` uses the `android-arm64` update key on Bionic. |
| `compiler/drive_core/toolchain/android_ndk.blood` | `android_ndk_host_tag(.Linux)` is arch-aware: `linux-arm64` on AArch64 Linux, `linux-x86_64` otherwise. Confirmed: NDK r31-beta1's Linux arm64 archive uses `toolchains/llvm/prebuilt/linux-arm64`. |
| `compiler/drive_core/toolchain/link_toolchain_tests.blood` | NDK discovery test expects the host-arch-appropriate Linux tag. |
| `std/os/fd/cpath.blood` | `faccessat_cpath_raw` retries with flags `0` when a nonzero-flag `faccessat` returns `EINVAL` on Bionic. Bionic's wrapper rejects `AT_EACCESS` outright; Android apps run with real and effective IDs equal, so the fallback preserves the intended check. |
| `compiler/dev/worker.blood` | `private_worker_dir_path` on Bionic uses `$TMPDIR` (Termux sets it to `$PREFIX/tmp`), then `$PREFIX/tmp`, failing closed if neither is an absolute path. Desktop POSIX keeps `/tmp/$prefix-$uid`. |
| `compiler/drive/daemon/server.blood` | Daemon endpoint validation compares against the resolved `private_worker_dir_path("bloodd")` instead of the hardcoded `/tmp/bloodd-$uid`. |
| `compiler/drive/cache/objs_lease.blood` | `open_objs_lease_dir_raw` retries with explicit `match` steps on each `Result`: after a missing `objs/` returns `-1` from the safe-root open, it creates the directory via `ensure_cache_dir`, reopens it, and takes the shared lease (a diagnostic build verified `ensure ok` / `open2 raw=4` / `dir_raw=4` on the phone). |
| `compiler/drive/cache/safe_fs.blood` | Cache safe-root verification falls back to an `O_PATH` directory open on Linux `EACCES`, for both the root `/` open and child components (children are confirmed to be real directories first, never symlinks). Execute-only ancestors such as Android's `/data/data` (`0711`) and the unreadable `/` on a physical Termux phone can be traversed but not opened `O_RDONLY`; this targets the object-cache lease and automatic-prune warnings. |

## Runtime smoke test without a phone

The compiler was exercised in an Android 14 (API 34) ARM64 Bionic userland
assembled from AOSP's `arm64-v8a-34_r04` default system image:

1. Extract `system.img` from the emulator system-image zip (GPT; partition 2 is
   the Android `super` dynamic partition). Parse the LP metadata in `super` to
   locate the `system` extent (or use `lpunpack`), then use `debugfs` on that
   ext4 image.
2. The runtime `libc.so`, `libdl.so`, `libm.so`, and `linker64` live in the
   `com.android.runtime` APEX: dump `/system/apex/com.android.runtime.apex`,
   unzip its `apex_payload.img`, and extract `/lib64/bionic/{libc,libdl,libm}.so`
   and `/bin/linker64` into a minimal root with
   `/system/bin/linker64` and `/system/lib64/*.so`.
3. Run the compiler with `qemu-aarch64` (static user-mode binary) under `proot`
   (needed so guest absolute paths and the current directory behave like a
   root filesystem) with host `/tmp`, `/proc`, `/dev`, and `/sys` bound.

Results with `proot -q qemu-aarch64 -R <android-root> ...`:

- `blood-android --version` → `blood 0.0.23 (store vintage #ce5d0f30)`.
- In a minimal package with no standard-library references and
  `BLOOD_STD_STORE=0`:
  - `blood-android check` → `ok: check` (the store and compiler pipeline run
    under Bionic).
  - `blood-android build` (no `--target`) → refuses with
    `no complete Android NDK found ...`, proving the compiler now defaults its
    native target to `android-arm64` instead of asking for an x86-64 Linux
    toolchain.

QEMU notes:

- The early smoke test used a tiny ARM64 `LD_PRELOAD` shim forwarding
  `faccessat` to raw `faccessat2` (syscall 439). That was initially assumed to
  be a QEMU quirk, but the physical Termux run exposed the same `EINVAL`:
  Bionic's `faccessat` wrapper itself rejects every nonzero flag (confirmed by
  disassembling `libc.so`; it returns `EINVAL` before reaching the kernel).
  After the patch, the smoke test runs **without** the shim.
- A linker warning about missing `/linkerconfig/ld.config.txt` is harmless in
  this minimal root.

## Field notes from the first physical Termux run

On a real Android phone running Termux with release `exp1`:

- Download (41.93 MiB), SHA-256 (`76622f...601bc`) matched.
- `./blood-0.0.23-android-arm64 --version` printed:

  ```text
  blood 0.0.23
  store     #ce5d0f30
  host      aarch64-unknown-linux-android28
  ```

  This confirmed the compiler runs natively on Bionic and that
  `std.os.bionic()` correctly identifies the host as Android.

- Running `BLOOD_STD_STORE=0 ./blood-0.0.23-android-arm64 check` in a minimal
  package failed with:

  ```text
  error: cache path "/tmp/blood-cache-10350" is not usable: stat private directory failed
  ```

  Root causes found in the compiler source:

  1. `std.os.faccessat` was called with `AT_EACCESS` to validate the private
     cache directory. Bionic's `faccessat` wrapper returns `EINVAL` for any
     nonzero flags, so `$HOME/.cache/blood` was rejected as "parent directory
     is not writable" and Blood fell back to its temporary cache candidate.
  2. `blood.dev.private_worker_dir_path` hardcodes `/tmp/$prefix-$uid` on
     POSIX. Android/Termux has no `/tmp`, so creating the fallback cache/lock
     directory failed with `stat private directory failed`.

  Fixes: retry `faccessat` with flags `0` on Bionic `EINVAL`; use `$TMPDIR`
  (or `$PREFIX/tmp`) for private worker/lock directories on Bionic; align the
  daemon endpoint validation with the resolved worker directory.

- After the fix, the QEMU Bionic smoke test with a fresh `HOME` and `TMPDIR`
  (and no `LD_PRELOAD` shim) creates `$HOME/.cache/blood`, returns
  `ok: check`, and shows `build` defaulting to `android-arm64`.
- Release `exp2` was then downloaded to the physical Termux device:
  SHA-256 `22c0993c...7005` matched, and:

  ```text
  ~/mini $ BLOOD_STD_STORE=0 ~/blood-0.0.23-android-arm64 check
  clean                     11
  4 ms

  ~/mini $ BLOOD_STD_STORE=0 ~/blood-0.0.23-android-arm64 build
  error: no complete Android NDK found (need clang, ld.lld, sysroot/usr/include,
  and API 28 crtbegin_so.o); install the Android NDK (API 28+) and set
  ANDROID_NDK_HOME or ANDROID_HOME, or set BLOOD_CC
  ```

  So the patched compiler now checks projects natively on a physical Android
  phone, and its default native target is confirmed as `android-arm64` on
  device.

### On-device build with Termux Clang

Termux packages installed: `clang 21.1.8`, `lld 21.1.8`, `llvm 21.1.8`,
`ndk-sysroot 29`. Then, in the minimal package:

```sh
BLOOD_CC=$PREFIX/bin/clang BLOOD_STD_STORE=0 \
  ~/blood-0.0.23-android-arm64 build -o mini-bin
```

Observed output:

```text
blood: warning: shared object cache lease unavailable for
  /data/data/com.termux/files/home/.cache/blood/objs; using local store
warning: automatic cache prune skipped: permission denied opening cache root:
  /data/data/com.termux/files/home/.cache/blood
built mini-bin 17.8 KiB 1.22 s
emit 890 ms

$ file mini-bin
mini-bin: ELF shared object, 64-bit LSB arm64, dynamic (/system/bin/linker64),
for Android 30, built by NDK r29 (14206865), stripped

$ chmod +x mini-bin && ./mini-bin; echo "exit=$?"
exit=0
```

Notes:

- Blood does not need an NDK directory layout when `BLOOD_CC` points at Termux's
  Clang; it compiled, linked, and produced a runnable Bionic executable.
- The resulting binary reports "for Android 30, built by NDK r29" because
  Termux's Clang/ndk-sysroot package supplies the platform headers/crt objects;
  Blood's requested `android28` triple does not change the platform notes that
  Termux's sysroot writes.
- Two **non-fatal** cache warnings appear (the build still succeeds and uses
  the local store):
  1. `shared object cache lease unavailable for .../.cache/blood/objs; using
     local store`
  2. `automatic cache prune skipped: permission denied opening cache root:
     .../.cache/blood`

  They pointed at the object-cache safe-root/prune path under Termux's home
  directory. **Root cause (confirmed with device diagnostics and fixed in
  `exp3`):** Android's `/data/data` is mode `0711` (execute-only for apps:
  `drwxr-x--x root root`), and `/data/user/0 -> /data/data`. Blood's
  cache safe-root verification reopened every path component from `/` with
  `O_RDONLY | O_DIRECTORY`, which fails `EACCES` on that execute-only ancestor
  even though traversal works (the cache root itself was `0700` and owned by
  the app UID, and `~/.cache/blood/objs` was never created because the lease
  path bailed out before `ensure_cache_dir`). An `O_PATH` fallback on Linux
  `EACCES` (verified to be a real directory first) fixes both warnings.

  Verified on a host by placing `BLOOD_CACHE_DIR` under an execute-only
  (`0111`) ancestor: before the fix the same two warnings appeared and `objs/`
  stayed absent; after the fix the build was warning-free and `objs/` was
  populated. `exp3` contained that child-component fix.

  On the physical phone, `exp3` still showed both warnings. A small native
  probe showed why: on that phone even
  `open("/", O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)` returns `EACCES`, and
  the root-down walk opens `/` before reaching any child fallback. A second
  probe confirmed that `O_PATH|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC` succeeds for
  `/` and every component down to `~/.cache/blood` (only the not-yet-created
  `objs` leaf returned `ENOENT`). `exp4` added the `O_PATH` fallback to the
  root open as well; on device this removed the automatic-prune warning, but
  the lease line still appeared and `objs/` was still absent. A diagnostic
  build with stage prints in `open_objs_lease_dir_raw` then produced, on the
  phone:

  ```text
  DIAG validate ok: /data/data/com.termux/files/home/.cache/blood/objs
  DIAG open1 raw=-1
  DIAG ensure ok
  DIAG open2 raw=4
  DIAG dir_raw=4
  ```

  with no cache warnings. `exp5` shipped that explicit-`match` lease retry
  without the debug prints and was confirmed on the same physical Termux
  device:

  ```text
  blood-src $ ... build --std-store ~/std-store-sealed
  sealed  std-store  386 source files · /data/data/com.termux/files/home/std-store-sealed

  hello $ ... build android_hello.main -o hello-android
  built  hello-android  123.2 KiB        5.81 s
  emit 4875 ms

  hello $ ./hello-android
  hello from blood on android, fib(10) = 55

  hello $ ls ~/.cache/blood/objs | head
  o02afe5bfb3950a117e1c2b093dd02bbbd...o  object_receipt  ...
  ```

  Both cache warnings are gone and object files are populated under
  `~/.cache/blood/objs/`.

### On-device std-store and the hello example

With a Blood source checkout matching the compiler build and Termux Clang on
the phone, the Android compiler sealed its own std-store:

```sh
cd ~/blood-src
BLOOD_TOOLCHAIN=local BLOOD_STD_STORE=0 BLOOD_CC=$PREFIX/bin/clang \
  ~/blood-0.0.23-android-arm64 build --std-store ~/std-store-sealed
```

Then, with `BLOOD_STD_STORE=$HOME/std-store-sealed` and
`BLOOD_CC=$PREFIX/bin/clang` in `examples/hello-android/`:

```text
$ ~/blood-0.0.23-android-arm64 check
clean
5 ms

$ ~/blood-0.0.23-android-arm64 build android_hello.main -o hello-android
blood: warning: shared object cache lease unavailable for
  /data/data/com.termux/files/home/.cache/blood/objs; using local store
warning: automatic cache prune skipped: permission denied opening cache root:
  /data/data/com.termux/files/home/.cache/blood
built hello-android 123.2 KiB          5.91 s
emit 5161 ms

$ chmod +x hello-android && ./hello-android
hello from blood on android, fib(10) = 55
```

So on a physical Android phone in Termux, the Blood compiler now:

- checks a std-using project (`clean`),
- builds a standalone 123.2 KiB Android ARM64 executable in ~6 s, and
- produces a binary that runs correctly on the phone.

The two non-fatal cache-lease/prune warnings from the minimal build also appear
here; correctness is unaffected.

A first `test --engine vm src/main_tests.blood` attempt reported
`refused src/main_tests.blood: unknown test target`. That was a missing-file
mistake in the test shell session (`~/hello/src` contained only `main.blood` at
that point), not a compiler rejection. After fetching `src/main_tests.blood`
into the project, the VM test ran on the phone:

```text
$ BLOOD_STD_STORE=$HOME/std-store-sealed BLOOD_CC=$PREFIX/bin/clang \
    ~/blood-0.0.23-android-arm64 test --engine vm src/main_tests.blood
  android_hello
1 passed
```

So the clang-free VM test engine also works on the physical Android device
with the on-device std-store.

### On-device Android shared-library (`cdylib`) build

The `examples/jni-smoke/` package (Blood `@export` plus C `ANativeActivity` and
JNI entry points) was built on the phone with the same environment:

```text
$ ~/blood-0.0.23-android-arm64 check
clean
1 ms

$ ~/blood-0.0.23-android-arm64 build android_smoke --emit cdylib \
    --target android-arm64 -o libandroid_smoke.so
blood: warning: shared object cache lease unavailable for
  /data/data/com.termux/files/home/.cache/blood/objs; using local store
warning: automatic cache prune skipped: permission denied opening cache root:
  /data/data/com.termux/files/home/.cache/blood
built libandroid_smoke.so 114.2 KiB       5.59 s
emit 3243 ms                              link 1936 ms

$ file libandroid_smoke.so
libandroid_smoke.so: ELF shared object, 64-bit LSB arm64, for Android 30,
built by NDK r29 (14206865), stripped

$ readelf -d libandroid_smoke.so | grep -E 'SONAME|NEEDED'
 0x0000000000000001 (NEEDED)   Shared library: [libdl.so]
 0x0000000000000001 (NEEDED)   Shared library: [libc.so]
 0x000000000000000e (SONAME)   Library soname: [libandroid_smoke.so]
```

This exercised Termux Clang compiling C sources and the Android NDK headers
(`<android/native_activity.h>`, `<jni.h>`) as well as Blood's Android `cdylib`
linking, all on the phone without an NDK directory. The same two non-fatal
cache warnings appeared; correctness and output were unaffected (see the
`O_PATH` cache fix above, included in `exp3`).

The exported dynamic symbols were confirmed on-device with `llvm-nm`:

```text
000000000002fa0 T ANativeActivity_onCreate
000000000002fa4 T JNI_OnLoad
000000000006560 T android_smoke_add
```

## Findings from the port

1. **Std-store is tied to the compiler binary identity.** `sysroot.k2`'s
   manifest stores an `image` hash of the compiler binary that sealed it. A
   cross-built `blood-android` cannot mount the release `linux-arm64` or any
   host-built std-store; it refuses with "the K2 sysroot manifest does not
   match this compiler". It needs a std-store produced by itself:
   `blood build --std-store DIR`. That command cannot be combined with
   `--target` and compiles/links std for the compiler's native target, so on a
   phone it needs a working on-device C toolchain.
2. **`blood check` does not need std-store if the package does not reference
   std.** Setting `BLOOD_STD_STORE=0` with a minimal package validated the
   compiler runtime without building the full std store under QEMU (checking
   the full std source from scratch under TCG exceeded 10 minutes).
3. **NDK Linux arm64 host tools exist only in NDK r31-beta1 so far** and use
   the `linux-arm64` prebuilt tag. Stable r28c/r30 NDKs ship x86-64 Linux host
   tools only. The NDK's Linux arm64 `clang-23` is a statically linked Linux
   PIE (musl runtime, `RUNPATH` includes `aarch64-unknown-linux-musl`; there is
   no Bionic-style `/system/bin/linker64` interpreter), so it fits Linux arm64
   userlands (a Linux arm64 desktop, the Android 16 Linux Terminal Debian VM,
   or proot-distro Ubuntu) rather than running directly on Bionic/Termux,
   which needs a Bionic toolchain such as Termux Clang.
4. **API level canonicalization is still fixed at 28.** The patch works around
   the four missing symbols instead of making `android<N>` carry the API level
   into the canonical triple; that remains a separate improvement.
5. **Bionic marker detection can be reused.** `std.os.bionic()` uses the same
   `android_set_abort_message` marker that `std.sys.poll.backend` already uses
   to gate raw syscalls, so the two now agree on what counts as Android.

## Host regression checks run with the patch

- `blood check compiler/drive_core/ std/` and
  `blood check compiler/drive_core/ std/ compiler/dev/ compiler/drive/daemon/`
  → `ok: check`.
- `std/perf_tests.blood`: 49 passed.
- `std/sys/fs/os_tests.blood`: 8 passed.
- `std/os/fd_tests.blood` (includes `access_bytes` cases): 33 passed.
- `compiler/drive_core/toolchain/manage_tests.blood`: 56 passed.
- `compiler/drive_core/toolchain/update_tests.blood`: 24 passed.
- `compiler/drive_core/toolchain/link_toolchain_tests.blood`: 46 passed.
- Patched compiler self-build for Linux x86-64: succeeds, ~7.1 GB peak RSS.
- Patched compiler cross-build for Android ARM64: succeeds, ~8.7 GB peak RSS,
  ~1 min on 12 desktop cores; 43,978,512-byte PIE executable.

## Not yet verified

- Building and running the compiler in a glibc userland such as the Android 16
  Linux Terminal Debian VM using the existing `linux-arm64` build.
- Packaging an APK around the on-device-built `.so` (the `cdylib` itself is
  verified on-device; a `pkg/ui/android` full app and APK packager are not).
- Release CI for an `android-arm64` archive, installer detection, and API-level
  targeting.

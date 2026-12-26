# On-device quickstart: Blood compiler on Android (Termux, Bionic)

This is the verified path to a working Blood compiler running natively on an
Android phone in Termux, with an on-device sealed std-store and working
`check`, `build`, `test --engine vm`, and Android `cdylib` output.

**Verified environment (December 2026):**

- Physical Android ARM64 phone running Termux (Bionic)
- Release `v0.0.23-android-arm64-exp5` of the compiler in this repository
- Blood source commit `d24a6eea196434d55288451f51129b365c0afde4` (reports `0.0.23`)
- Termux packages: `clang 21.1.8`, `lld 21.1.8`, `llvm 21.1.8`,
  `ndk-sysroot 29`

> **Automated path:** from a clone of this repository on the phone, run
> `sh scripts/termux-setup.sh`. It performs every step below (package install,
> checksum verification, mini smoke check, Blood source download, std-store
> seal, hello build/test/run, and jni-smoke cdylib build). The rest of this page
> is the same flow step by step for learning or troubleshooting.

## 0. Prerequisites

- Termux installed from F-Droid or the Termux GitHub releases (not the stale
  Play Store build).
- An ARM64 Android phone with enough free storage (roughly 1 GB for Termux
  packages, the compiler, the Blood source checkout, and the sealed std-store).
- Internet access from the phone.
- The repository cloned on the phone:

```sh
pkg install -y git
git clone <this-repository-url> ~/blood-android
cd ~/blood-android
```

Every command below assumes `~/blood-android` is this repository. Set up a
work directory and a helper for the repository slug:

```sh
LAB="$HOME/blood-lab"
mkdir -p "$LAB"
REPO_SLUG=$(git -C "$HOME/blood-android" remote get-url origin | \
  sed -E 's#^git@github.com:##; s#^https://github.com/##; s#\.git$##')
```

## 1. Download and verify the compiler

```sh
cd "$LAB"
TAG=v0.0.23-android-arm64-exp5
ASSET=blood-0.0.23-android-arm64
curl -fL -o "$ASSET" "https://github.com/$REPO_SLUG/releases/download/$TAG/$ASSET"
curl -fL -O "https://github.com/$REPO_SLUG/releases/download/$TAG/SHA256SUMS.txt"
sha256sum -c SHA256SUMS.txt
chmod +x "$ASSET"
./"$ASSET" --version
```

Expected:

```text
blood-0.0.23-android-arm64: OK
blood 0.0.23
store     #ce5d0f30
host      aarch64-unknown-linux-android28
```

`host aarch64-unknown-linux-android28` confirms the compiler recognizes the
Android/Bionic host.

## 2. Install Termux Clang

```sh
pkg install -y clang lld file binutils
clang --version
```

This pulls in LLVM/LLD and Termux's NDK sysroot package; `file`/`binutils`
provide `file` and `readelf` for the verification steps. Blood uses it through
`BLOOD_CC=$PREFIX/bin/clang` (no NDK directory layout is needed).

## 3. Smoke-test the compiler with a `std`-free package

```sh
cp -R "$HOME/blood-android/examples/mini-no-std" "$LAB/mini"
cd "$LAB/mini"
rm -rf .blood mini-bin
BLOOD_STD_STORE=0 "$LAB/$ASSET" check
BLOOD_CC="$PREFIX/bin/clang" BLOOD_STD_STORE=0 "$LAB/$ASSET" build -o mini-bin
./mini-bin
```

Expected:

- `check` prints `clean` (the CLI shows a status plus timing).
- `build` prints `built mini-bin 17.8 KiB ...` with **no cache warnings**.
- `./mini-bin` exits 0.
- `ls ~/.cache/blood/objs | head` shows cached object files and `object_receipt`.

## 4. Get the matching Blood source checkout

The on-device std-store must be sealed by the exact compiler binary, using the
standard library source from the commit that compiler was built from.

```sh
cd "$LAB"
curl -fL -o blood-src.tar.gz \
  https://github.com/anomalyco/blood/archive/d24a6eea196434d55288451f51129b365c0afde4.tar.gz
rm -rf blood-src
mkdir blood-src
tar -xzf blood-src.tar.gz -C blood-src --strip-components=1
```

If you ever accidentally overwrite files in `$LAB/blood-src` (for example by
running example commands in the wrong directory), re-run the `rm -rf` +
extract lines above.

## 5. Seal the std-store on the phone

```sh
rm -rf "$LAB/std-store-sealed"
cd "$LAB/blood-src"
BLOOD_TOOLCHAIN=local BLOOD_STD_STORE=0 BLOOD_CC="$PREFIX/bin/clang" \
  "$LAB/$ASSET" build --std-store "$LAB/std-store-sealed"
ls "$LAB/std-store-sealed"
```

Expected: `sealed std-store 386 source files ...` and a directory containing
`sysroot.k2` and `k2-std/`.

Re-run this seal step whenever the compiler binary changes; a std-store sealed
by one compiler binary does not match another build.

## 6. Check, test, build, and run the std-using hello example

```sh
rm -rf "$LAB/hello"
cp -R "$HOME/blood-android/examples/hello-android" "$LAB/hello"
cd "$LAB/hello"
rm -rf .blood hello-android

export BLOOD_STD_STORE="$LAB/std-store-sealed"
export BLOOD_CC="$PREFIX/bin/clang"
BIN="$LAB/$ASSET"

"$BIN" check
"$BIN" test --engine vm src/main_tests.blood
"$BIN" build android_hello.main -o hello-android
chmod +x hello-android
./hello-android
ls ~/.cache/blood/objs | head
```

Expected:

```text
clean
1 passed
built hello-android 123.2 KiB ...
hello from blood on android, fib(10) = 55
```

No cache warnings should appear on `exp5`.

## 7. Build an Android shared library (`cdylib`)

```sh
rm -rf "$LAB/jni-smoke"
cp -R "$HOME/blood-android/examples/jni-smoke" "$LAB/jni-smoke"
cd "$LAB/jni-smoke"
rm -rf .blood libandroid_smoke.so

"$BIN" build android_smoke --emit cdylib --target android-arm64 -o libandroid_smoke.so
file libandroid_smoke.so
readelf -d libandroid_smoke.so | grep -E 'SONAME|NEEDED'
llvm-nm -D --defined-only libandroid_smoke.so | \
  grep -E 'ANativeActivity_onCreate|JNI_OnLoad|android_smoke_add'
```

Expected:

- `ELF shared object, 64-bit LSB arm64 ... stripped`
- `NEEDED` only `libdl.so` and `libc.so`
- `SONAME libandroid_smoke.so`
- Exported `T` symbols: `ANativeActivity_onCreate`, `JNI_OnLoad`,
  `android_smoke_add`

## 8. Save the environment for new shells

```sh
cat > "$LAB/env.sh" <<EOF
export BLOOD_ANDROID_BIN="$LAB/$ASSET"
export BLOOD_STD_STORE="$LAB/std-store-sealed"
export BLOOD_CC="$PREFIX/bin/clang"
EOF
. "$LAB/env.sh"
```

Then in any project directory:

```sh
"$BLOOD_ANDROID_BIN" check
"$BLOOD_ANDROID_BIN" build <entry> -o <output>
"$BLOOD_ANDROID_BIN" test --engine vm <tests.blood>
```

Or define a shell helper in your Termux `.bashrc`/`.zshrc`:

```sh
. "$HOME/blood-lab/env.sh"
blood() { "$BLOOD_ANDROID_BIN" "$@"; }
```

## Troubleshooting and field notes

- **`/tmp/...: Permission denied` or `No such file or directory`** — Termux has
  no writable `/tmp`. Use `$HOME`, `$TMPDIR`, or `$PREFIX/tmp`.
- **`std-store ... cannot be read by this compiler (the K2 sysroot manifest does
  not match this compiler ...)`** — the std-store was sealed by a different
  compiler binary. Re-run the seal step from a clean directory.
- **`error: no complete Android NDK found ...`** — set
  `BLOOD_CC=$PREFIX/bin/clang` for builds; `check` and `test --engine vm` do not
  need it.
- **`refused ...: unknown test target`** — the test file is missing from the
  path you passed (for example `src/main_tests.blood` was not downloaded).
- **Object-cache lease/prune warnings** — fixed in `exp5` by the `O_PATH`
  fallback and explicit-match lease retry. Confirm your binary's SHA-256 is
  `ea4f850f82e541481b5ec7233850771dae624ea0ee76802f005b0070b737e83e`, and check
  `ls ~/.cache/blood/objs`.
- **Odd `command not found` / `syntax error near unexpected token '('`** — an
  expected-output line was pasted into the shell; harmless, just a stray
  command.
- **Do not run upstream `install.sh` inside Termux**: it detects
  `Linux aarch64` and downloads the glibc `linux-arm64` archive, which cannot
  run on Bionic. Use the release asset from this repository.
- **Don't run the mini/hello steps while still inside `$LAB/blood-src`** —
  downloads using relative `src/...` paths can overwrite the Blood checkout's
  manifest files. Use absolute paths or `cp -R` as shown above.

## Cleanup

Removing the lab directory removes the downloaded compiler, sealed std-store,
source checkout, and example builds:

```sh
rm -rf "$HOME/blood-lab" "$HOME/.cache/blood"
```

Uninstall Termux packages only if nothing else needs them:

```sh
pkg uninstall clang lld
```

## What is still not covered

- Packaging the built `libandroid_smoke.so` into an installable APK (see
  [`04-roadmap.md`](04-roadmap.md)).
- Running on a glibc userland such as the Android 16 Linux Terminal Debian VM
  (use the upstream `linux-arm64` Blood release; see
  [`01-on-device-linux.md`](01-on-device-linux.md)).
- Prebuilt release CI for an `android-arm64` compiler archive and upstreaming
  the patch.

#!/system/bin/sh
# Set up the experimental Blood android-arm64 compiler on an Android phone in
# Termux, seal its std-store, and build/run the repository examples.
#
# Run from a clone of this repository:
#   pkg install -y git && git clone <this-repo-url> blood-android
#   cd blood-android && sh scripts/termux-setup.sh
#
# Optional environment overrides:
#   BLOOD_ANDROID_REPO=owner/repo   (defaults to the clone's origin remote)
#   BLOOD_ANDROID_TAG=v0.0.23-android-arm64-exp5
#   BLOOD_SRC_COMMIT=d24a6eea196434d55288451f51129b365c0afde4
#   BLOOD_WORK_DIR=$HOME/blood-lab
#
# This script is for Termux/Bionic on Android. On a glibc Linux userland
# (desktop or a Debian VM) use the upstream Blood linux-arm64 release instead.

set -eu

say() { printf '\n==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

if [ -z "${PREFIX:-}" ] || ! command -v pkg >/dev/null 2>&1; then
    die "run this inside Termux on Android (PREFIX and pkg are required)"
fi

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)

REPO_SLUG="${BLOOD_ANDROID_REPO:-}"
if [ -z "$REPO_SLUG" ]; then
    if command -v git >/dev/null 2>&1 && git -C "$REPO_DIR" remote get-url origin >/dev/null 2>&1; then
        origin=$(git -C "$REPO_DIR" remote get-url origin)
        REPO_SLUG=$(printf '%s\n' "$origin" | sed -E 's#^git@github.com:##; s#^ssh://git@github.com/##; s#^https://github.com/##; s#\.git$##')
    fi
fi
[ -n "$REPO_SLUG" ] || die "cannot determine the GitHub repo; set BLOOD_ANDROID_REPO=owner/repo"

TAG="${BLOOD_ANDROID_TAG:-v0.0.23-android-arm64-exp5}"
ASSET="blood-0.0.23-android-arm64"
BLOOD_SRC_COMMIT="${BLOOD_SRC_COMMIT:-d24a6eea196434d55288451f51129b365c0afde4}"
WORK="${BLOOD_WORK_DIR:-$HOME/blood-lab}"
BIN="$WORK/$ASSET"
STORE="$WORK/std-store-sealed"
SRC="$WORK/blood-src"

# ---------------------------------------------------------------------------
say "Checking the repository examples"
[ -f "$REPO_DIR/examples/mini-no-std/package.blood" ] || die "run this script from a checkout of the blood-android repository"
[ -f "$REPO_DIR/examples/hello-android/package.blood" ] || die "missing examples/hello-android"
[ -f "$REPO_DIR/examples/jni-smoke/package.blood" ] || die "missing examples/jni-smoke"

# ---------------------------------------------------------------------------
say "Installing Termux packages (clang, lld, curl, tar, file, binutils)"
pkg install -y curl clang lld tar file binutils >/dev/null

command -v clang >/dev/null 2>&1 || die "clang is not available after pkg install"
command -v curl >/dev/null 2>&1 || die "curl is not available after pkg install"

# ---------------------------------------------------------------------------
say "Downloading and verifying Blood android-arm64 compiler ($TAG)"
mkdir -p "$WORK"
BASE_URL="https://github.com/$REPO_SLUG/releases/download/$TAG"
curl -fL -o "$BIN" "$BASE_URL/$ASSET"
curl -fL -o "$WORK/SHA256SUMS.txt" "$BASE_URL/SHA256SUMS.txt"
( cd "$WORK" && sha256sum -c SHA256SUMS.txt ) || die "SHA-256 verification failed"
chmod +x "$BIN"
"$BIN" --version

# ---------------------------------------------------------------------------
say "Smoke test: std-free minimal package"
rm -rf "$WORK/mini"
cp -R "$REPO_DIR/examples/mini-no-std" "$WORK/mini"
cd "$WORK/mini"
rm -rf .blood mini-bin
BLOOD_STD_STORE=0 "$BIN" check
BLOOD_CC="$PREFIX/bin/clang" BLOOD_STD_STORE=0 "$BIN" build -o mini-bin
./mini-bin

# ---------------------------------------------------------------------------
say "Downloading Blood source checkout for the matching std-store"
mkdir -p "$WORK"
if [ ! -f "$WORK/blood-src.tar.gz" ] || ! tar -tzf "$WORK/blood-src.tar.gz" >/dev/null 2>&1; then
    curl -fL -o "$WORK/blood-src.tar.gz" \
        "https://github.com/anomalyco/blood/archive/$BLOOD_SRC_COMMIT.tar.gz"
fi
rm -rf "$SRC"
mkdir -p "$SRC"
tar -xzf "$WORK/blood-src.tar.gz" -C "$SRC" --strip-components=1

# ---------------------------------------------------------------------------
say "Sealing the on-device std-store with this compiler"
rm -rf "$STORE"
( cd "$SRC" && BLOOD_TOOLCHAIN=local BLOOD_STD_STORE=0 BLOOD_CC="$PREFIX/bin/clang" \
    "$BIN" build --std-store "$STORE" )
[ -f "$STORE/sysroot.k2" ] || die "std-store sealing did not produce sysroot.k2"

# ---------------------------------------------------------------------------
say "Building, testing, and running examples/hello-android"
rm -rf "$WORK/hello"
cp -R "$REPO_DIR/examples/hello-android" "$WORK/hello"
cd "$WORK/hello"
rm -rf .blood hello-android
export BLOOD_STD_STORE="$STORE"
export BLOOD_CC="$PREFIX/bin/clang"
"$BIN" check
"$BIN" test --engine vm src/main_tests.blood
"$BIN" build android_hello.main -o hello-android
chmod +x hello-android
./hello-android

# ---------------------------------------------------------------------------
say "Building examples/jni-smoke as an Android cdylib"
rm -rf "$WORK/jni-smoke"
cp -R "$REPO_DIR/examples/jni-smoke" "$WORK/jni-smoke"
cd "$WORK/jni-smoke"
rm -rf .blood libandroid_smoke.so
"$BIN" build android_smoke --emit cdylib --target android-arm64 -o libandroid_smoke.so
file libandroid_smoke.so
readelf -d libandroid_smoke.so | grep -E 'SONAME|NEEDED'

# ---------------------------------------------------------------------------
cat > "$WORK/env.sh" <<EOF
export BLOOD_ANDROID_BIN="$BIN"
export BLOOD_STD_STORE="$STORE"
export BLOOD_CC="$PREFIX/bin/clang"
EOF

say "Done"
printf '%s\n' \
    "Compiler:  $BIN" \
    "Std store: $STORE" \
    "Env file:  $WORK/env.sh" \
    "" \
    "In new shells run:" \
    "  . $WORK/env.sh" \
    "" \
    "Then use the compiler from any project directory:" \
    "  $BIN check" \
    "  $BIN build <entry> -o <output>" \
    "  $BIN test --engine vm <tests.blood>"

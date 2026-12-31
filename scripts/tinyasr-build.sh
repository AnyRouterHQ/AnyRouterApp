#!/usr/bin/env bash
# Builds Packages/TinyASRBinary/CTinyASR.xcframework from a pinned tinyasr commit (iOS device and Simulator).
# Needs Xcode and rustup. XcodeGen runs it before it generates the project; a build of the pinned commit is reused.
set -euo pipefail

COMMIT=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
TARGETS=(aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios)

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/Packages/TinyASRBinary/CTinyASR.xcframework"
STAMP="$OUT/.commit"
[ "$(cat "$STAMP" 2>/dev/null)" = "$COMMIT" ] && exit 0

PATH="$HOME/.cargo/bin:$PATH"
command -v rustup >/dev/null || { echo "error: tinyasr needs rustup (https://rustup.rs)" >&2; exit 1; }

mkdir -p "$ROOT/build"
WORK="$(mktemp -d "$ROOT/build/tinyasr.XXXXXX")"
SRC="$WORK/src"
mkdir -p "$SRC" "$WORK/sim" "$WORK/include/CTinyASR"
# Only the sources: the repository also holds about 1.3 GB of models, which the app downloads on demand instead.
git -C "$SRC" init -q
git -C "$SRC" remote add origin https://github.com/dkaraush/tinyasr.git
git -C "$SRC" sparse-checkout set --no-cone '/*' '!/models/' '!/web/'
git -C "$SRC" fetch -q --depth 1 --filter=blob:none origin "$COMMIT"
git -C "$SRC" checkout -q FETCH_HEAD

rustup target add "${TARGETS[@]}"
# Xcode exports the SDK of the build it runs in; a cross build picks its own.
unset SDKROOT
export IPHONEOS_DEPLOYMENT_TARGET=17.0
for target in "${TARGETS[@]}"; do
  cargo build --release --features c-api --target "$target" --manifest-path "$SRC/Cargo.toml" --target-dir "$WORK/target"
done

lipo -create -output "$WORK/sim/libtinyasr.a" \
  "$WORK/target/aarch64-apple-ios-sim/release/libtinyasr.a" "$WORK/target/x86_64-apple-ios/release/libtinyasr.a"
# The module map sits in a folder of its own: two static libraries with a module.modulemap at the top of their
# headers collide in Xcode's include folder.
cp "$SRC/include/tinyasr.h" "$WORK/include/CTinyASR/"
printf 'module CTinyASR {\n    header "tinyasr.h"\n    export *\n}\n' > "$WORK/include/CTinyASR/module.modulemap"
xcodebuild -create-xcframework \
  -library "$WORK/target/aarch64-apple-ios/release/libtinyasr.a" -headers "$WORK/include" \
  -library "$WORK/sim/libtinyasr.a" -headers "$WORK/include" \
  -output "$WORK/CTinyASR.xcframework"
echo "$COMMIT" > "$WORK/CTinyASR.xcframework/.commit"
# Replace the old build only once the new one is whole.
if [ -e "$OUT" ]; then mv "$OUT" "$WORK/previous"; fi
mv "$WORK/CTinyASR.xcframework" "$OUT"

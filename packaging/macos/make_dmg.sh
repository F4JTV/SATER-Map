#!/usr/bin/env bash
# ============================================================================
#  SATER Map - the macOS application and its disk image
#
#  One "SATER Map.app" for Apple silicon and Intel Macs alike (a universal
#  binary: Qt's macOS build from qt.io is universal itself), Qt and its QML
#  modules inside (macdeployqt), in a disk image with a link to the
#  Applications folder to drag it onto.  The release workflow runs it on a
#  GitHub macOS runner; any Mac with Xcode's command line tools, CMake,
#  Ninja and Qt from qt.io does too.
#
#  The application is signed ad hoc, not with an Apple Developer ID, and
#  not notarised: the first time, macOS refuses to open it until it is
#  allowed in System Settings > Privacy & Security ("Open Anyway"), or
#  opened with a right click > Open.
#
#  Usage:
#    packaging/macos/make_dmg.sh <qt-dir>     e.g. ~/Qt/6.11.2/macos
#  Environment:
#    OUT_DIR   where the disk image goes (the project root)
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QT_DIR="${1:?usage: $0 <qt-dir>, e.g. ~/Qt/6.11.2/macos}"
OUT_DIR="${OUT_DIR:-$ROOT}"
BUILD="$ROOT/build-macos"
MIN_MACOS="13.0"         # the oldest macOS Qt 6.11 runs on

say()  { printf '  %s\n' "$*"; }
step() { printf '\n== %s\n' "$*"; }
die()  { printf '\n[X] %s\n' "$*" >&2; exit 1; }

[ -x "$QT_DIR/bin/macdeployqt" ] || die "No Qt at $QT_DIR (bin/macdeployqt missing)."
VERSION="$(sed -n 's/^project(SaterMap VERSION \([0-9.]*\).*/\1/p' "$ROOT/CMakeLists.txt" | head -1)"
[ -n "$VERSION" ] || die "No version in CMakeLists.txt."

step "SATER Map $VERSION, universal, Qt from $QT_DIR"
rm -rf "$BUILD"
cmake -S "$ROOT" -B "$BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_PREFIX_PATH="$QT_DIR" \
    -DCMAKE_OSX_ARCHITECTURES="arm64;x86_64" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN_MACOS" \
    -DSATER_BUILD_TESTS=OFF \
    -DSATER_MODEM=OFF || die "Configuration failed."
cmake --build "$BUILD" -j"$(sysctl -n hw.ncpu)" || die "Compilation failed."

APP="$BUILD/SATER Map.app"
[ -d "$APP" ] || die "$APP was not built."
ARCHS="$(lipo -archs "$APP/Contents/MacOS/SATER Map")"
say "Architectures: $ARCHS"
case "$ARCHS" in *arm64*x86_64*|*x86_64*arm64*) ;; *) die "Not a universal binary ($ARCHS)." ;; esac

step "Qt inside the application (macdeployqt)"
# -qmldir: the QML is compiled into the program, so macdeployqt reads its
# imports from the sources.
"$QT_DIR/bin/macdeployqt" "$APP" -qmldir="$ROOT/qml" -verbose=1 || die "macdeployqt failed."

step "Ad hoc signature"
# Apple silicon runs no unsigned code, and macdeployqt's changes to the
# libraries broke the signatures the linker had put on them.
codesign --force --deep --sign - "$APP" || die "codesign failed."
codesign --verify --deep --strict "$APP" || die "The signature does not verify."

step "Disk image"
STAGE="$BUILD/dmg"
rm -rf "$STAGE"
mkdir -p "$STAGE" "$OUT_DIR"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="$OUT_DIR/SATER_Map-$VERSION-macOS-universal.dmg"
rm -f "$DMG"
hdiutil create -volname "SATER Map $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" \
    || die "hdiutil failed."

step "Result"
say "$DMG ($(du -h "$DMG" | cut -f1))"

#!/usr/bin/env bash
# ============================================================================
#  SATER Map - an AppImage, for the Linux distributions without a package
#
#  One file that runs without installing, Qt and its QML modules inside,
#  on the x86_64 distributions at least as recent as the system it was
#  built on (their C library): build it on the oldest system to cover.
#  The release workflow builds it on Ubuntu 22.04 with Qt from qt.io.
#
#  linuxdeploy and its Qt plugin gather the libraries and Qt's plugins
#  (fetched from their GitHub releases into the build folder).  The QML of
#  the program is compiled into it, so the plugin reads its imports from
#  the sources (QML_SOURCES_PATHS), as windeployqt does on Windows.
#
#  Usage:
#    packaging/appimage/make_appimage.sh [qt-dir]
#      qt-dir   the Qt installation (.../6.11.2/gcc_64); without it, the
#               qmake6 or qmake in PATH (a distribution's Qt: a local try)
#  Environment:
#    OUT_DIR                   where the AppImage goes (the project root)
#    APPIMAGE_EXTRACT_AND_RUN  1 where FUSE is missing (containers)
#  Needs cmake, ninja, a C++ compiler and curl.
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QT_DIR="${1:-}"
OUT_DIR="${OUT_DIR:-$ROOT}"
WORK="$ROOT/build-appimage"
BUILD="$WORK/build"
APPDIR="$WORK/AppDir"
TOOLS="$WORK/tools"
ARCH="$(uname -m)"
LINUXDEPLOY_URL="https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-$ARCH.AppImage"
QT_PLUGIN_URL="https://github.com/linuxdeploy/linuxdeploy-plugin-qt/releases/download/continuous/linuxdeploy-plugin-qt-$ARCH.AppImage"

say()  { printf '  %s\n' "$*"; }
step() { printf '\n== %s\n' "$*"; }
die()  { printf '\n[X] %s\n' "$*" >&2; exit 1; }

VERSION="$(sed -n 's/^project(SaterMap VERSION \([0-9.]*\).*/\1/p' "$ROOT/CMakeLists.txt" | head -1)"
[ -n "$VERSION" ] || die "No version in CMakeLists.txt."

CMAKE_QT=()
if [ -n "$QT_DIR" ]; then
    [ -x "$QT_DIR/bin/qmake" ] || die "No Qt at $QT_DIR (bin/qmake missing)."
    export QMAKE="$QT_DIR/bin/qmake"
    CMAKE_QT=(-DCMAKE_PREFIX_PATH="$QT_DIR")
    # linuxdeploy finds Qt's libraries the way the system loader would.
    export LD_LIBRARY_PATH="$QT_DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
else
    QMAKE="$(command -v qmake6 || command -v qmake || true)"
    [ -n "$QMAKE" ] || die "No Qt given and no qmake in PATH."
    export QMAKE
fi

step "SATER Map $VERSION, $ARCH, Qt from $("$QMAKE" -query QT_INSTALL_PREFIX)"
rm -rf "$BUILD" "$APPDIR"
cmake -S "$ROOT" -B "$BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DSATER_BUILD_TESTS=OFF \
    -DSATER_MODEM=OFF \
    "${CMAKE_QT[@]}" || die "Configuration failed."
cmake --build "$BUILD" -j"$(nproc)" || die "Compilation failed."
DESTDIR="$APPDIR" cmake --install "$BUILD" >/dev/null || die "Installation into the AppDir failed."

# The desktop entry starts the program by name: the AppImage runs it from
# its own usr/bin.  The AppStream file stays out (its desktop id is the
# package's, which appimagetool would refuse for an AppImage).
DESKTOP="$APPDIR/usr/share/applications/sater-map.desktop"
sed -i 's|^Exec=.*|Exec=sater-map|' "$DESKTOP"
rm -rf "$APPDIR/usr/share/metainfo"

step "linuxdeploy"
mkdir -p "$TOOLS"
for url in "$LINUXDEPLOY_URL" "$QT_PLUGIN_URL"; do
    file="$TOOLS/$(basename "$url")"
    [ -s "$file" ] || curl -fsSL -o "$file" "$url" || die "Could not download $url"
    chmod +x "$file"
done

# Also what Qt's own QML loads at run time and no source of ours imports:
# the file dialog of Qt Quick (on desktops without a native one) lists its
# folders with Qt.labs.folderlistmodel.
mkdir -p "$WORK/qml-runtime"
cat > "$WORK/qml-runtime/RuntimeImports.qml" <<'EOF'
import QtQuick
import QtQuick.Dialogs
import Qt.labs.folderlistmodel
QtObject {}
EOF
export QML_SOURCES_PATHS="$ROOT/qml:$WORK/qml-runtime"
# X11 (xcb) only: Wayland desktops run it through XWayland.
export LDAI_OUTPUT="SATER_Map-$VERSION-$ARCH.AppImage"
export PATH="$TOOLS:$PATH"     # linuxdeploy looks for its plugins in PATH
( cd "$WORK" && "$TOOLS/linuxdeploy-$ARCH.AppImage" \
    --appdir "$APPDIR" \
    --executable "$APPDIR/usr/bin/sater-map" \
    --desktop-file "$DESKTOP" \
    --icon-file "$ROOT/packaging/icons/256x256/sater-map.png" \
    --plugin qt \
    --output appimage ) || die "linuxdeploy failed."

mkdir -p "$OUT_DIR"
mv -f "$WORK/$LDAI_OUTPUT" "$OUT_DIR/"
step "Result"
say "$OUT_DIR/$LDAI_OUTPUT ($(du -h "$OUT_DIR/$LDAI_OUTPUT" | cut -f1))"

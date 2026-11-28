#!/usr/bin/env bash
# ============================================================================
#  SATER Map - the Debian package of one distribution, built inside it
#
#  Run by the release workflow (.github/workflows/release.yml) in a Debian
#  or Ubuntu container: amd64 for Ubuntu, arm64 and armhf through QEMU for
#  Raspberry Pi OS (Debian bookworm and trixie are its base).  The build
#  dependencies come from the distribution itself, so the package depends
#  on the library versions that distribution has; make_deb.sh does the
#  rest.  The package is then named after the distribution, so that the
#  release can carry several side by side:
#
#      sater-map_<version>_<label>_<arch>.deb
#
#  Usage, from the project root, as root in the container:
#      scripts/ci/deb_in_container.sh <label> [output-dir]
#      scripts/ci/deb_in_container.sh ubuntu24.04 dist
#
#  Locally (Docker, and QEMU's binfmt handlers for ARM):
#      docker run --rm --platform linux/arm64 -v "$PWD:/src" -w /src \
#          debian:bookworm scripts/ci/deb_in_container.sh raspios-bookworm dist
# ============================================================================
set -euo pipefail

LABEL="${1:?usage: $0 <label> [output-dir]}"
OUT="${2:-dist}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

[ "$(id -u)" -eq 0 ] || { echo "Run this as root, in a throw-away container." >&2; exit 1; }
command -v apt-get >/dev/null 2>&1 || { echo "Not a Debian-based system." >&2; exit 1; }

export DEBIAN_FRONTEND=noninteractive
# Only what the build needs: under QEMU every package installed costs.
cat > /etc/apt/apt.conf.d/99-sater-map-build <<'EOF'
APT::Install-Recommends "0";
APT::Install-Suggests "0";
EOF

# shellcheck disable=SC1091
. /etc/os-release
echo "== ${PRETTY_NAME:-unknown system}, $(dpkg --print-architecture)"

cd "$ROOT"
bash ./make_deb.sh --deps --clean

# shellcheck disable=SC2012   # our own file names, no surprises
DEB="$(ls -t sater-map_*.deb 2>/dev/null | head -1)"
[ -n "$DEB" ] || { echo "make_deb.sh produced no package." >&2; exit 1; }
VERSION="$(dpkg-deb -f "$DEB" Version)"
ARCH="$(dpkg-deb -f "$DEB" Architecture)"

mkdir -p "$OUT"
TARGET="$OUT/sater-map_${VERSION}_${LABEL}_${ARCH}.deb"
mv -f "$DEB" "$TARGET"
echo "== $TARGET"
dpkg-deb -f "$TARGET" Package Version Architecture Depends

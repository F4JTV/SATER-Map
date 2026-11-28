#!/usr/bin/env bash
# ============================================================================
#  SATER Map - the notes of a GitHub release
#
#  The CHANGELOG.md entry of the version (the lines under "## <version>",
#  up to the next version), then which file to download for which system.
#  Used by the release workflow (.github/workflows/release.yml).
#
#  Usage:  scripts/ci/release_notes.sh <version>  > notes.md
# ============================================================================
set -euo pipefail

VERSION="${1:?usage: $0 <version>}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

CHANGES="$(awk -v v="$VERSION" '
    /^## / { if (found) exit; split($2, f, " "); if (f[1] == v) { found = 1; next } }
    found { print }
' "$ROOT/CHANGELOG.md")"

if [ -n "${CHANGES//[[:space:]]/}" ]; then
    printf '## Changes\n%s\n\n' "$CHANGES"
else
    printf 'See CHANGELOG.md.\n\n'
fi

cat <<EOF
## Downloads

| System | File |
|---|---|
| Windows 10 and 11, 64-bit | \`SATER_Map-$VERSION-setup.exe\` (installer), or \`SATER_Map-$VERSION-portable-win64.zip\` (unzip and run, settings and data kept in its folder) |
| Ubuntu 24.04 | \`sater-map_${VERSION}_ubuntu24.04_amd64.deb\` |
| Ubuntu 26.04 | \`sater-map_${VERSION}_ubuntu26.04_amd64.deb\` |
| Other Linux distributions, x86_64 | \`SATER_Map-$VERSION-x86_64.AppImage\` (make it executable and run it) |
| Raspberry Pi OS 12 (bookworm) | \`sater-map_${VERSION}_raspios-bookworm_arm64.deb\` (64-bit), \`sater-map_${VERSION}_raspios-bookworm_armhf.deb\` (32-bit) |
| Raspberry Pi OS 13 (trixie) | \`sater-map_${VERSION}_raspios-trixie_arm64.deb\` (64-bit), \`sater-map_${VERSION}_raspios-trixie_armhf.deb\` (32-bit) |
| macOS 13 and later, Apple silicon and Intel | \`SATER_Map-$VERSION-macOS-universal.dmg\` |
| Android 9 and later, 64-bit | \`SATER_Map-$VERSION-arm64-v8a.apk\` |

Install a \`.deb\` with \`sudo apt install ./<file>.deb\` (apt, not dpkg -i: it pulls the
dependencies). The 32-bit Raspberry Pi packages need a Raspberry Pi 2 or later.
The macOS application is not notarised: the first time, allow it in
System Settings > Privacy & Security ("Open Anyway"). \`SHA256SUMS.txt\` lists
the checksum of every file.
EOF

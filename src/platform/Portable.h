/*
 * Portable.h - a copy of SATER Map that keeps everything in its own folder.
 *
 * The portable Windows archive carries a file portable.txt next to the
 * program.  With it, the settings go to an INI file there instead of the
 * registry, and the presets, the mission and the map tiles to folders
 * there instead of the user's: the folder can travel on a USB stick, and
 * leaves nothing behind on the computer.  Without it, nothing changes.
 *
 * This file is part of SATER Map.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#pragma once

#include <QString>

namespace portable {

// The folder of a portable copy (the program's own folder, when
// portable.txt is there), or empty.  Looked at once.
QString root();

// Called once in main(), after the application's names are set and before
// anything reads a setting: the settings in <root>/settings.  Nothing when
// the copy is not portable.
void applySettingsLocation();

// Tests: this folder as the portable root (empty: not portable).
void setRootForTesting(const QString &dir);

} // namespace portable

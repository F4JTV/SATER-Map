/*
 * Portable.cpp - a copy of SATER Map that keeps everything in its own folder.
 *
 * This file is part of SATER Map.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include "Portable.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QSettings>

namespace {

bool g_known = false;
QString g_root;

} // namespace

QString portable::root()
{
    if (!g_known) {
        g_known = true;
        const QString dir = QCoreApplication::applicationDirPath();
        if (!dir.isEmpty() && QFileInfo::exists(QDir(dir).filePath(QStringLiteral("portable.txt")))) g_root = dir;
    }
    return g_root;
}

void portable::applySettingsLocation()
{
    const QString dir = root();
    if (dir.isEmpty()) return;
    // QSettings() everywhere in the program then reads and writes
    // <root>/settings/SATER_Map/SATER_Map.ini.
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, QDir(dir).filePath(QStringLiteral("settings")));
    QSettings::setDefaultFormat(QSettings::IniFormat);
}

void portable::setRootForTesting(const QString &dir)
{
    g_known = true;
    g_root = dir;
}

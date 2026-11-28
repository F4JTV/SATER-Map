/*
 * AppController.cpp - theme, language, platform facts and small services.
 *
 * This file is part of SATER Map.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include "AppController.h"

#include "i18n/Translator.h"
#include "platform/AndroidUi.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QGuiApplication>
#include <QLocale>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QSettings>

namespace {
const QStringList kThemes = {QStringLiteral("light"), QStringLiteral("dark"), QStringLiteral("red"),
                             QStringLiteral("amber")};
}

AppController::AppController(QObject *parent)
    : QObject(parent)
    , m_translator(new CatalogTranslator(this))
{
    QSettings s;
    const QString theme = s.value(QStringLiteral("ui/theme"), QStringLiteral("light")).toString();
    m_theme = kThemes.contains(theme) ? theme : QStringLiteral("light");
    const QString lang = s.value(QStringLiteral("ui/language"), QStringLiteral("auto")).toString();
    m_language = (lang == QLatin1String("en") || lang == QLatin1String("fr")) ? lang : QStringLiteral("auto");
    m_keepScreenOn = s.value(QStringLiteral("ui/keepScreenOn"), false).toBool();
    applyLanguage();
    androidui::setKeepScreenOn(m_keepScreenOn);
    // QCoreApplication::quit(), whoever calls it: see eventFilter().
    if (QCoreApplication *app = QCoreApplication::instance()) app->installEventFilter(this);
}

AppController::~AppController() = default;

void AppController::setTheme(const QString &theme)
{
    if (!kThemes.contains(theme) || theme == m_theme) return;
    m_theme = theme;
    QSettings().setValue(QStringLiteral("ui/theme"), m_theme);
    emit themeChanged();
}

void AppController::setLanguage(const QString &language)
{
    const QString lang = (language == QLatin1String("en") || language == QLatin1String("fr")) ? language
                                                                                              : QStringLiteral("auto");
    if (lang == m_language) return;
    m_language = lang;
    QSettings().setValue(QStringLiteral("ui/language"), m_language);
    applyLanguage();
    if (m_engine) m_engine->retranslate();
    emit languageChanged();
}

void AppController::applyLanguage()
{
    bool wantFrench = m_language == QLatin1String("fr");
    if (m_language == QLatin1String("auto")) wantFrench = QLocale::system().language() == QLocale::French;
    if (wantFrench == m_installed) return;
    if (wantFrench) QCoreApplication::installTranslator(m_translator);
    else QCoreApplication::removeTranslator(m_translator);
    m_installed = wantFrench;
}

void AppController::setKeepScreenOn(bool on)
{
    if (on == m_keepScreenOn) return;
    m_keepScreenOn = on;
    QSettings().setValue(QStringLiteral("ui/keepScreenOn"), on);
    androidui::setKeepScreenOn(on);
    emit keepScreenOnChanged();
}

bool AppController::android() const
{
#ifdef Q_OS_ANDROID
    return true;
#else
    return false;
#endif
}

QString AppController::version() const
{
    return QCoreApplication::applicationVersion();
}

QString AppController::qtVersion() const
{
    return QString::fromLatin1(qVersion());
}

bool AppController::flatRendering() const
{
    return QQuickWindow::graphicsApi() == QSGRendererInterface::Software;
}

void AppController::copyToClipboard(const QString &text)
{
    if (QClipboard *cb = QGuiApplication::clipboard()) cb->setText(text);
}

void AppController::haptic()
{
    androidui::haptic();
}

void AppController::activated()
{
    androidui::hideSystemBars();
    androidui::setKeepScreenOn(m_keepScreenOn);
    // Back from the system's battery dialog, maybe.
    emit backgroundChanged();
}

bool AppController::backgroundAllowed() const
{
    return androidui::backgroundAllowed();
}

bool AppController::eventFilter(QObject *watched, QEvent *event)
{
    // QCoreApplication::quit() closes the windows before the event loop
    // ends, and gives up if one refuses.  On Android the window refuses
    // its closing as the back gesture (on another page than the map, a
    // menu open: those close first); Qt quits that way when the activity
    // goes (the application swiped off the recent tasks), and that quit
    // was lost - the process ran on in the background, APRS with it.
    // Seen here first, the quit is known to the window's handler.
    if (event->type() == QEvent::Quit && watched == QCoreApplication::instance() && !m_quitting) {
        m_quitting = true;
        emit quittingChanged();
    }
    return QObject::eventFilter(watched, event);
}

void AppController::quit()
{
    if (m_quitting) return;
    m_quitting = true;
    emit quittingChanged();
    emit quitRequested();
}

void AppController::allowBackground()
{
    androidui::requestBackground();
}

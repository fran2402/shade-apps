#pragma once
// For the apps with a WebMap (they link WebEngineQuick; the rest of common doesn't).
// The default web profile is off-the-record: no disk cache, so every launch fetched the map's
// style, fonts, sprites and tiles again. Name it, and it keeps them in ~/.cache/<app>/web.
// Call after the QGuiApplication exists and before the QML loads.

#include <QDir>
#include <QStandardPaths>
#include <QtWebEngineQuick/QQuickWebEngineProfile>

namespace Shade {
inline void webProfile(const char *app)
{
    QQuickWebEngineProfile *p = QQuickWebEngineProfile::defaultProfile();
    const QString name = QString::fromLatin1(app);
    p->setStorageName(name);
    p->setOffTheRecord(false);
    p->setCachePath(QDir::homePath() + QStringLiteral("/.cache/") + name + QStringLiteral("/web"));
    p->setPersistentStoragePath(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/") + name + QStringLiteral("/web"));
    p->setHttpCacheType(QQuickWebEngineProfile::DiskHttpCache);
    p->setHttpCacheMaximumSize(512 * 1024 * 1024);
}
}

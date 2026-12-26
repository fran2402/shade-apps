#pragma once

#include <QFileSystemWatcher>
#include <QJsonObject>
#include <QObject>
#include <QProcess>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// The shell's color roles, taken from the wallpaper by shade/scripts/wallcolors.py.
// Starts from the last result (cached), so a window opens in the right colors at once,
// then runs the extraction again and follows every change of the wallpaper.
class Palette : public QObject
{
    Q_OBJECT
    // not "Palette": that is also a QtQuick type
    QML_NAMED_ELEMENT(WallPalette)
    QML_SINGLETON
    Q_PROPERTY(QVariantMap colors READ colors NOTIFY changed)

public:
    explicit Palette(QObject *parent = nullptr);
    QVariantMap colors() const { return m_colors; }

    Q_INVOKABLE void refresh();

signals:
    void changed();

private:
    void apply(const QByteArray &json, bool cache);
    QString shadeDir() const;
    QString wallConfig() const;
    QString settingsPath() const;
    QString signature() const;
    static QString tuning(const QJsonObject &s);
    QString cachePath() const;

    QVariantMap m_colors;
    QFileSystemWatcher m_watch;
    QString m_sig;                 // signature() at the last extraction
    QProcess m_proc;
};

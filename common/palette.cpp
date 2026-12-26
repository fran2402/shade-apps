#include "palette.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QTimer>

// wallcolors.py's keys → the names Pal.qml gives them
static const QHash<QString, QString> kRename = {
    {QStringLiteral("onPrimary"), QStringLiteral("primaryInk")},
    {QStringLiteral("onSecondary"), QStringLiteral("secondaryInk")},
    {QStringLiteral("onTertiary"), QStringLiteral("tertiaryInk")},
};

Palette::Palette(QObject *parent) : QObject(parent)
{
    QFile cache(cachePath());
    if (cache.open(QIODevice::ReadOnly))
        apply(cache.readAll(), false);

    connect(&m_proc, &QProcess::finished, this, [this](int code, QProcess::ExitStatus st) {
        if (st == QProcess::NormalExit && code == 0)
            apply(m_proc.readAllStandardOutput(), true);
    });
    // editors and scripts replace the file rather than write it: watch again after each change
    connect(&m_watch, &QFileSystemWatcher::fileChanged, this, [this](const QString &path) {
        QTimer::singleShot(150, this, [this, path] {
            if (!m_watch.files().contains(path) && QFileInfo::exists(path))
                m_watch.addPath(path);
            // settings.json changes for many reasons: extract again only when the color choice did
            if (signature() != m_sig)
                refresh();
        });
    });
    // the picture (the wall's config) and the color choice (Settings → Appearance → colors)
    for (const QString &p : {wallConfig(), settingsPath()})
        if (QFileInfo::exists(p))
            m_watch.addPath(p);

    QTimer::singleShot(0, this, &Palette::refresh);
}

QString Palette::shadeDir() const
{
    const QString env = qEnvironmentVariable("SHADE_DIR");
    if (!env.isEmpty())
        return env;
    return QDir::homePath() + QStringLiteral("/.config/quickshell/shade");
}

QString Palette::wallConfig() const
{
    return QDir::homePath() + QStringLiteral("/.config/quickshell/wall/config.json");
}

QString Palette::settingsPath() const
{
    return QDir::homePath() + QStringLiteral("/.config/shade/settings.json");
}

// what the palette depends on: the wallpaper and Settings' color source and style
QString Palette::signature() const
{
    auto read = [](const QString &path) {
        QFile f(path);
        return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
    };
    const QJsonObject s = read(settingsPath());
    return read(wallConfig()).value(QStringLiteral("image")).toString() + QLatin1Char('\n')
           + s.value(QStringLiteral("colors.source")).toString() + QLatin1Char('\n')
           + s.value(QStringLiteral("colors.style")).toString() + QLatin1Char('\n')
           + tuning(s);
}

// the fine-tuning and own colours (Settings → Wallpaper & colour), as one line: wallcolors.py
// reads them from settings.json itself, this only notices that they changed
QString Palette::tuning(const QJsonObject &s)
{
    QString out;
    for (const char *k : {"colors.chroma", "colors.lightness", "colors.tertiaryTurn", "colors.secondaryTurn",
                          "colors.ground", "colors.contrast", "colors.overrides"})
        out += QString::fromUtf8(QJsonDocument(QJsonArray{s.value(QLatin1String(k))}).toJson(QJsonDocument::Compact));
    return out;
}

QString Palette::cachePath() const
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
                        + QStringLiteral("/shade-apps");
    QDir().mkpath(dir);
    return dir + QStringLiteral("/palette.json");
}

void Palette::refresh()
{
    QFile f(wallConfig());
    if (!f.open(QIODevice::ReadOnly))
        return;
    QString image = QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("image")).toString();
    if (image.isEmpty())
        return;
    if (image.startsWith(QLatin1Char('~')))
        image = QDir::homePath() + image.mid(1);
    if (image.startsWith(QStringLiteral("file://")))
        image = image.mid(7);

    m_sig = signature();
    const QString script = shadeDir() + QStringLiteral("/scripts/wallcolors.py");
    if (!QFileInfo::exists(script) || m_proc.state() != QProcess::NotRunning)
        return;
    m_proc.start(QStringLiteral("python3"), {script, image});
}

void Palette::apply(const QByteArray &json, bool cache)
{
    const QJsonObject o = QJsonDocument::fromJson(json).object();
    if (o.isEmpty() || o.contains(QStringLiteral("error")))
        return;
    QVariantMap next;
    for (auto it = o.begin(); it != o.end(); ++it) {
        if (!it.value().isString())
            continue;
        next.insert(kRename.value(it.key(), it.key()), it.value().toString());
    }
    if (next == m_colors)
        return;
    m_colors = next;
    emit changed();
    if (cache) {
        QFile out(cachePath());
        if (out.open(QIODevice::WriteOnly | QIODevice::Truncate))
            out.write(json);
    }
}

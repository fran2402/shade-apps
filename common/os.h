#pragma once

#include <QJSValue>
#include <QObject>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

// What QML needs from the system, for every shade app: run a program and get its output
// (asynchronously, a JS callback), start one detached, small files, folders, the clipboard.
class Os : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString home READ home CONSTANT)

public:
    explicit Os(QObject *parent = nullptr) : QObject(parent) {}

    QString home() const;

    // cb(code, stdout, stderr); code -1: it didn't start (not installed) or timed out
    Q_INVOKABLE void run(const QStringList &cmd, const QJSValue &cb = {}, const QString &input = {}, int timeoutMs = 60000);
    Q_INVOKABLE bool detach(const QStringList &cmd);
    Q_INVOKABLE bool has(const QString &program) const;
    // the print dialog (shade-print). temporary: made for this, goes away with it (put it in cacheDir("shade-print"))
    Q_INVOKABLE bool print(const QString &path, const QString &title, bool temporary = false) const;
    Q_INVOKABLE void openUrl(const QString &url) const;

    Q_INVOKABLE QString expand(const QString &path) const;              // ~, file://
    Q_INVOKABLE QString read(const QString &path, qint64 maxBytes = 4 << 20) const;
    Q_INVOKABLE bool write(const QString &path, const QString &text) const;
    Q_INVOKABLE QVariant readJson(const QString &path) const;
    Q_INVOKABLE bool writeJson(const QString &path, const QVariant &value) const;
    Q_INVOKABLE bool exists(const QString &path) const;
    Q_INVOKABLE bool isDir(const QString &path) const;
    Q_INVOKABLE bool mkpath(const QString &path) const;
    // files in a folder matching the globs, in natural order ("2" before "10"), full paths
    Q_INVOKABLE QStringList list(const QString &dir, const QStringList &globs = {}) const;
    Q_INVOKABLE QVariantMap info(const QString &path) const;            // name, dir, size, modified, suffix
    Q_INVOKABLE bool trash(const QString &path) const;
    Q_INVOKABLE void copy(const QString &text) const;
    Q_INVOKABLE QString cacheDir(const QString &app) const;              // ~/.cache/<app>, made
    Q_INVOKABLE QString dataDir(const QString &app) const;               // ~/.local/share/<app>, made
};

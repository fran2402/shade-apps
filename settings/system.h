#pragma once

#include <QJSValue>
#include <QObject>
#include <QStringList>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

// Everything the settings pages ask of the system, for QML: commands (async, with a callback),
// files, JSON, D-Bus calls, folder sizes on a worker thread, mounted drives, desktop entries.
// Pages hold the logic; this only reaches what QML can't.
class Sys : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString home READ home CONSTANT)
    Q_PROPERTY(QString shadeDir READ shadeDir CONSTANT)
    Q_PROPERTY(QString qtVersion READ qtVersion CONSTANT)

public:
    explicit Sys(QObject *parent = nullptr);

    QString home() const;
    QString shadeDir() const;
    QString qtVersion() const { return QString::fromLatin1(qVersion()); }

    // cmd[0] with the rest as arguments; cb(code, stdout, stderr). A missing program: code -1.
    Q_INVOKABLE void run(const QStringList &cmd, const QJSValue &cb = QJSValue(), const QString &input = QString(), int timeoutMs = 20000);
    Q_INVOKABLE bool has(const QString &program) const;          // on $PATH
    Q_INVOKABLE void detach(const QStringList &cmd);              // start and forget
    Q_INVOKABLE void openUrl(const QString &url);
    Q_INVOKABLE void openTerminal(const QStringList &cmd, const QString &title = QString());

    Q_INVOKABLE QString read(const QString &path, int maxBytes = 4 << 20) const;
    Q_INVOKABLE bool write(const QString &path, const QString &text);   // atomic, makes the folder
    Q_INVOKABLE bool exists(const QString &path) const;
    Q_INVOKABLE bool isDir(const QString &path) const;
    Q_INVOKABLE QStringList list(const QString &dir, const QStringList &nameFilters = {}, bool dirs = false) const;
    Q_INVOKABLE QString expand(const QString &path) const;      // ~ and file://
    Q_INVOKABLE bool removeTree(const QString &path);           // only below $HOME
    Q_INVOKABLE QVariant readJson(const QString &path) const;
    Q_INVOKABLE bool writeJson(const QString &path, const QVariant &value);

    // cb(ok, results[] | error)
    Q_INVOKABLE void dbus(const QString &bus, const QString &service, const QString &path,
                          const QString &iface, const QString &method, const QVariantList &args = {},
                          const QJSValue &cb = QJSValue());
    Q_INVOKABLE void dbusProp(const QString &bus, const QString &service, const QString &path,
                              const QString &iface, const QString &prop, const QJSValue &cb);

    Q_INVOKABLE QVariantList drives() const;                     // mounted block devices
    Q_INVOKABLE QVariantMap storage(const QString &path) const;  // { total, free, fs, device }

    // applications: [{ id, name, icon, exec, mime[] }] (deduplicated, user entries first)
    Q_INVOKABLE QVariantList apps(const QString &mime = QString()) const;
    Q_INVOKABLE QVariantList autostart() const;                  // ~/.config/autostart + system ones
    Q_INVOKABLE bool setAutostart(const QString &id, bool on);

    Q_INVOKABLE QStringList fonts(bool monospaceOnly) const;
    Q_INVOKABLE void copy(const QString &text);
    Q_INVOKABLE QString hostName() const;
    Q_INVOKABLE QString kernel() const;
    Q_INVOKABLE double uptime() const;

private:
    void call(const QJSValue &cb, const QJSValueList &args);
};

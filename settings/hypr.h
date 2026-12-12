#pragma once

#include <QJSValue>
#include <QObject>
#include <QStringList>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

// Hyprland: read options live (hyprctl getoption), change them live and keep them in
// ~/.config/hypr/shade-settings.conf, which the main config loads last (so it wins).
// The file holds plain "section:option = value" lines plus keyword lines that can repeat
// (monitor, gesture, windowrule, animation, env); lines the app doesn't manage are kept as they are.
// With a Lua config (hyprland.lua, where `hyprctl keyword` doesn't exist) changes go live through
// `hyprctl eval`, and every save also writes shade-settings.lua, the same lines as hl.* calls,
// which hyprland.lua loads instead.
class Hypr : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool running READ running CONSTANT)
    Q_PROPERTY(bool sourced READ sourced NOTIFY sourcedChanged)
    Q_PROPERTY(QString confPath READ confPath CONSTANT)
    Q_PROPERTY(QString mainConf READ mainConf CONSTANT)

public:
    explicit Hypr(QObject *parent = nullptr);

    bool running() const;
    bool sourced() const;
    QString confPath() const;
    QString mainConf() const;

    // cb(value): number, bool-ish number, string ("custom" options such as gaps come as text); undefined if unknown
    Q_INVOKABLE void get(const QString &option, const QJSValue &cb);
    Q_INVOKABLE void set(const QString &option, const QVariant &value);
    Q_INVOKABLE QVariant saved(const QString &option, const QVariant &fallback = QVariant()) const;
    Q_INVOKABLE void unset(const QString &option);

    Q_INVOKABLE QStringList lines(const QString &keyword) const;               // e.g. "monitor"
    Q_INVOKABLE void setLines(const QString &keyword, const QStringList &values);
    Q_INVOKABLE void replaceLine(const QString &keyword, const QString &startsWith, const QString &value);

    Q_INVOKABLE void json(const QString &what, const QJSValue &cb);   // hyprctl -j <what>: cb(parsed)
    Q_INVOKABLE void dispatch(const QString &args);
    Q_INVOKABLE void reload();
    Q_INVOKABLE bool addSource();

signals:
    void sourcedChanged();
    void changed();
    void failed(const QString &message);   // a live change Hyprland refused

private:
    struct Line { QString key; QString value; QString raw; };
    void load();
    void save();
    void hyprctl(const QStringList &args, const QJSValue &cb = QJSValue());
    void apply(const QList<Line> &lines);
    void applyNext();
    QList<Line> m_pending;
    bool m_applying = false;   // live: hyprctl keyword, or eval with a Lua config
    bool lua() const;
    QString luaPath() const;

    QList<Line> m_lines;
};

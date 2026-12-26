#pragma once

#include <QObject>
#include <QJSValue>
#include <QSettings>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

// Small persistent key/value store for an app (recent files, last page, window size).
class Store : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // the interface scale, one setting for every shade app (Theme multiplies its sizes by it)
    Q_PROPERTY(double uiScale READ uiScale WRITE setUiScale NOTIFY uiScaleChanged)
    // the font of every shade app (Settings → Appearance); Maple Mono unless changed
    Q_PROPERTY(QString font READ font WRITE setFont NOTIFY fontChanged)
    // the default text size in px (Settings → Appearance → Font size): Theme's sizes step from it
    Q_PROPERTY(int fontSize READ fontSize WRITE setFontSize NOTIFY fontSizeChanged)

public:
    explicit Store(QObject *parent = nullptr) : QObject(parent) {}

    Q_INVOKABLE QVariant value(const QString &key, const QVariant &fallback = {}) const
    {
        return m_settings.value(key, fallback);
    }
    Q_INVOKABLE void setValue(const QString &key, const QVariant &value)
    {
        // a JS array or object arrives as a QJSValue, which QSettings can't write: plain values
        m_settings.setValue(key, value.metaType() == QMetaType::fromType<QJSValue>() ? value.value<QJSValue>().toVariant() : value);
    }
    // read again what other windows of the app have saved since
    Q_INVOKABLE void sync() { m_settings.sync(); }
    Q_INVOKABLE QStringList list(const QString &key) const
    {
        return m_settings.value(key).toStringList();
    }
    Q_INVOKABLE bool flag(const QString &key, bool fallback) const
    {
        return m_settings.value(key, fallback).toBool();
    }
    Q_INVOKABLE double number(const QString &key, double fallback) const
    {
        bool ok = false;
        const double v = m_settings.value(key).toDouble(&ok);
        return ok ? v : fallback;
    }
    // most recent first, without duplicates, at most `max`
    Q_INVOKABLE QStringList pushRecent(const QString &key, const QString &item, int max = 12)
    {
        QStringList list = m_settings.value(key).toStringList();
        list.removeAll(item);
        list.prepend(item);
        while (list.size() > max)
            list.removeLast();
        m_settings.setValue(key, list);
        return list;
    }

    double uiScale() const
    {
        const double v = m_shared.value(QStringLiteral("uiScale"), 1.0).toDouble();
        return v >= 0.5 && v <= 3.0 ? v : 1.0;
    }
    void setUiScale(double v)
    {
        if (qFuzzyCompare(v, uiScale()))
            return;
        m_shared.setValue(QStringLiteral("uiScale"), v);
        emit uiScaleChanged();
    }

    QString font() const
    {
        const QString f = m_shared.value(QStringLiteral("font")).toString();
        return f.isEmpty() ? QStringLiteral("Maple Mono") : f;
    }
    void setFont(const QString &f)
    {
        if (f == font())
            return;
        m_shared.setValue(QStringLiteral("font"), f);
        emit fontChanged();
    }

    int fontSize() const
    {
        const int v = m_shared.value(QStringLiteral("fontSize"), 12).toInt();
        return v >= 8 && v <= 24 ? v : 12;
    }
    void setFontSize(int v)
    {
        if (v == fontSize())
            return;
        m_shared.setValue(QStringLiteral("fontSize"), v);
        emit fontSizeChanged();
    }

signals:
    void uiScaleChanged();
    void fontChanged();
    void fontSizeChanged();

private:
    QSettings m_settings;
    QSettings m_shared{QStringLiteral("shade"), QStringLiteral("shade-apps")};
};

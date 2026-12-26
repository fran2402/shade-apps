#pragma once

#include "office.h"

#include <QQuickWindow>

// What the parts of the state are called; every document has them.
inline QStringList studioKeys()
{
    return {QStringLiteral("doc"), QStringLiteral("layers"), QStringLiteral("layer"), QStringLiteral("objects"), QStringLiteral("art"), QStringLiteral("colors"),
            QStringLiteral("history"), QStringLiteral("picked"), QStringLiteral("tool"), QStringLiteral("cursor"), QStringLiteral("typing"), QStringLiteral("says"), QStringLiteral("inside")};
}

// What the window needs that QML has not: copies other programs take, documents beside the first
// one, and how a pen leans.
class Native : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QPointF tilt READ tilt NOTIFY tiltChanged)
    Q_PROPERTY(QQuickWindow *window MEMBER m_window WRITE setWindow NOTIFY windowChanged)

public:
    using QObject::QObject;

    // a copy, as a picture and as a drawing (which may be empty). The file is read and taken away.
    Q_INVOKABLE void copyOut(const QString &png, const QString &svg, const QString &mark);
    // what our own last copy was marked with, while it is still what is on the clipboard
    Q_INVOKABLE QString mark() const;
    Q_INVOKABLE QString picture() const;
    Q_INVOKABLE QString drawing() const;

    Q_PROPERTY(Office *first READ first CONSTANT)
    Office *first() const;
    Q_INVOKABLE Office *another();
    Q_INVOKABLE void drop(Office *o);

    // a key as it is written in a shortcut, or nothing while only Ctrl and the like are held
    Q_INVOKABLE QString keyName(int key, int mods) const;

    QPointF tilt() const { return m_tilt; }
    void setWindow(QQuickWindow *w);
    bool eventFilter(QObject *o, QEvent *e) override;

signals:
    void tiltChanged();
    void windowChanged();

private:
    QPointF m_tilt;
    QPointer<QQuickWindow> m_window;
};

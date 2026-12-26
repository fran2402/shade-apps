#pragma once

#include "../engine/engine.h"

#include <QHash>
#include <QImage>
#include <QJSValue>
#include <QJsonObject>
#include <QQmlPropertyMap>
#include <QQuickItem>
#include <QQuickPaintedItem>
#include <qqmlregistration.h>

// A document and the engine it lives in (office/engine, a library per app with the same C
// interface). Everything is asked and answered without waiting: ask("run", { id, params }).
class Office : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("made by the app")
    Q_PROPERTY(QQmlPropertyMap *state READ state CONSTANT)

public:
    // keys: the parts of the state there will be, so that bindings can wait for them
    explicit Office(const QStringList &keys, QObject *parent = nullptr);
    ~Office() override;

    QQmlPropertyMap *state() { return &m_state; }
    QJsonObject raw(const QString &key) const { return m_raw.value(key); }
    QImage picture(const QString &key) const { return m_pictures.value(key); }
    void watch(const QString &key, const QVariantMap &arg);
    void unwatch(const QString &key);

    // then(value, error): called with one of them
    Q_INVOKABLE void ask(const QString &what, const QVariant &arg = {}, const QJSValue &then = {});
    Q_INVOKABLE void run(const QString &id, const QVariant &params = {}, const QJSValue &then = {});

    Q_INVOKABLE void toClipboard(const QVariantMap &what) const;       // text, html, rtf
    Q_INVOKABLE QVariantMap clipboard() const;                         // text, html, rtf, image (base64 PNG), files
    Q_INVOKABLE QString fontKind(const QString &family) const;         // math, mono, serif, sans, or nothing
    Q_INVOKABLE void openAnother(const QString &path = {}) const;      // a window of its own
    Q_INVOKABLE QString base64(const QString &file) const;             // a picture's bytes, up to 64 MB

signals:
    void failed(const QString &message, const QString &what);
    void rawChanged(const QString &key);
    void pictureChanged(const QString &key);

private:
    static void hear(void *user, int kind, uint64_t id, const char *json, const uint8_t *pixels, int w, int h);
    void answered(quint64 id, const QJsonObject &a);

    OfficeEngine *m_engine;
    QQmlPropertyMap m_state;
    QHash<QString, QJsonObject> m_raw;
    QHash<QString, QImage> m_pictures;
    QHash<quint64, QJSValue> m_waiting;
    QHash<QString, int> m_watchers;
    quint64 m_next = 1;
};

// One picture the engine draws (a page, a slide), kept up to date while the item is there. While a
// new size is on its way the old picture is stretched.
class Shot : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(Office *office MEMBER m_office NOTIFY askedChanged)
    Q_PROPERTY(QString key MEMBER m_key NOTIFY askedChanged)
    Q_PROPERTY(QVariantMap arg MEMBER m_arg NOTIFY askedChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)

public:
    explicit Shot(QQuickItem *parent = nullptr);
    ~Shot() override;
    bool ready() const { return !m_image.isNull(); }
    Q_INVOKABLE bool keep(const QString &path) const { return !m_image.isNull() && m_image.save(path, "PNG"); }

signals:
    void askedChanged();
    void readyChanged();

protected:
    void componentComplete() override;
    QSGNode *updatePaintNode(QSGNode *, UpdatePaintNodeData *) override;

private:
    void again();
    QPointer<Office> m_office;
    QString m_key, m_watched;
    QVariantMap m_arg;
    QImage m_image;
    bool m_fresh = false;
};

// Where a document is typed into: keys and what an input method makes. Keys with Ctrl or Alt go to
// the window's shortcuts, apart from those that move the caret.
class Typing : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QRectF caret MEMBER m_caret NOTIFY caretChanged)
    Q_PROPERTY(QString preedit READ preedit NOTIFY preeditChanged)
    Q_PROPERTY(bool spaceIsKey MEMBER m_space NOTIFY preeditChanged)

public:
    explicit Typing(QQuickItem *parent = nullptr);
    QString preedit() const { return m_preedit; }
    QVariant inputMethodQuery(Qt::InputMethodQuery q) const override;

signals:
    void typed(const QString &text);
    void pressed(const QString &key, bool ctrl, bool shift, bool alt);
    void caretChanged();
    void preeditChanged();

protected:
    bool event(QEvent *e) override;
    void keyPressEvent(QKeyEvent *e) override;
    void inputMethodEvent(QInputMethodEvent *e) override;

private:
    static QString name(int key);
    QRectF m_caret;
    QString m_preedit;
    bool m_space = false;
};

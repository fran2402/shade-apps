#pragma once

#include <QHash>
#include <QJSValue>
#include <QObject>
#include <QProcess>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// The mail helper (organizer-mail.py) as a QML singleton: call(cmd, args, cb) sends a request,
// cb(ok, data) gets the answer; what the helper says on its own arrives as event(name, data).
class Mail : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(QString error READ error NOTIFY readyChanged)

public:
    explicit Mail(QObject *parent = nullptr);
    ~Mail() override;

    Q_INVOKABLE void call(const QString &cmd, const QVariantMap &args = {}, const QJSValue &cb = {});
    Q_INVOKABLE void restart();
    bool ready() const { return m_ready; }
    QString error() const { return m_error; }

signals:
    void readyChanged();
    void event(const QString &name, const QVariant &data);

private:
    void start();
    void line(const QByteArray &l);
    QProcess m_proc;
    QByteArray m_buf;
    QHash<int, QJSValue> m_waiting;
    QList<QByteArray> m_queue;   // requests before the helper said ready
    int m_next = 1;
    bool m_ready = false;
    QString m_error;
};

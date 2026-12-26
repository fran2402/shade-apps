#pragma once

#include <QJSValue>
#include <QObject>
#include <QTimer>
#include <QVariant>
#include <QtQml/qqmlregistration.h>
#include <functional>

// The print system (CUPS), for QML and for the service. Every call goes out on a thread of its own
// and answers cb(error, value): error is "" when it worked, a sentence when it didn't. Attributes
// keep the names IPP gives them (printer-state, media-supported …), so what a printer says and what
// the interface reads are the same words. Changing printers needs no password for someone in the
// `wheel` group: cupsd knows who is at the other end of its socket.
class Cups : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool running READ running NOTIFY changed)            // cupsd answers
    Q_PROPERTY(bool ready READ ready NOTIFY changed)                // asked at least once
    Q_PROPERTY(QVariantList printers READ printers NOTIFY changed)  // without shade's own queue
    Q_PROPERTY(QVariantList jobs READ jobs NOTIFY changed)          // not finished yet
    Q_PROPERTY(QVariantList finished READ finished NOTIFY changed)  // the last ones that are
    Q_PROPERTY(bool watching READ watching WRITE setWatching NOTIFY watchingChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY devicesChanged)
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)

public:
    explicit Cups(QObject *parent = nullptr);

    bool running() const { return m_running; }
    bool ready() const { return m_ready; }
    QVariantList printers() const { return m_printers; }
    QVariantList jobs() const { return m_jobs; }
    QVariantList finished() const { return m_finished; }
    bool watching() const { return m_timer.isActive(); }
    void setWatching(bool on);
    bool searching() const { return m_searching; }
    QVariantList devices() const { return m_devices; }

    Q_INVOKABLE void refresh();
    // what it can do, and this person's defaults for it under "user"
    Q_INVOKABLE void caps(const QString &printer, const QJSValue &cb);
    Q_INVOKABLE void setDefaults(const QString &printer, const QVariantMap &options, const QJSValue &cb = {});
    // `how`: what the document needs first (Pages::arrange); empty: it goes as it is
    Q_INVOKABLE void print(const QString &printer, const QString &file, const QString &title, const QVariantMap &options, const QVariantMap &how, const QJSValue &cb = {});

    Q_INVOKABLE void search();                                          // fills devices as they answer
    Q_INVOKABLE void drivers(const QString &make, const QJSValue &cb);
    // { name, uri, driver ("everywhere" or a driver's name), info, location }
    Q_INVOKABLE void add(const QVariantMap &printer, const QJSValue &cb);
    Q_INVOKABLE void describe(const QString &printer, const QString &info, const QString &location, const QJSValue &cb = {});
    Q_INVOKABLE void remove(const QString &printer, const QJSValue &cb = {});
    Q_INVOKABLE void pause(const QString &printer, bool on, const QJSValue &cb = {});
    Q_INVOKABLE void job(int id, const QString &what, const QJSValue &cb = {});   // cancel · hold · release · restart

    // the same without waiting around for an event loop: for the service. "" or what went wrong
    static QString printNow(const QString &printer, const QString &file, const QString &title, const QVariantMap &options, const QVariantMap &how);

signals:
    void changed();
    void watchingChanged();
    void devicesChanged();

private:
    struct Answer { QString error; QVariant value; };
    void ask(std::function<Answer()> work, const QJSValue &cb, bool changes = false);

    QTimer m_timer;
    bool m_running = false, m_ready = false, m_busy = false, m_again = false, m_searching = false;
    QVariantList m_printers, m_jobs, m_finished, m_devices;
};

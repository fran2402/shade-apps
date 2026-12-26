#pragma once

#include <QFileSystemWatcher>
#include <QHash>
#include <QJSValue>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QTimer>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class QNetworkReply;

// Local AI for every shade app: the models Ollama serves on this machine (localhost:11434; the
// user service keeps them on the Samsung drive), and the switches in Settings → Local AI
// (settings.json "ai.*"). Nothing here talks to anything but localhost.
//
//   Ai.on("mail.summary")                 the feature is switched on and its model is installed
//   Ai.chat(messages, {role, label, format, images}, onText(sofar), onDone(ok, text)) → id
//   Ai.embed(texts, cb(ok, vectors)) → id        Ai.cancel(id)
//   Ai.pull(name) / Ai.remove(name)       Settings: fetch or drop a model (whisper:* too)
//
// While a job runs the app says so in $XDG_RUNTIME_DIR/shade-ai/<app>-<pid>.json, which the
// bar's AI module reads ("qwen3 8b thinking").
class Ai : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool enabled READ enabled NOTIFY configChanged)
    Q_PROPERTY(bool online READ online NOTIFY onlineChanged)
    Q_PROPERTY(bool starting READ starting NOTIFY onlineChanged)
    Q_PROPERTY(QVariantList models READ models NOTIFY modelsChanged)        // installed: {name, size, caps[]}
    Q_PROPERTY(QVariantList features READ features CONSTANT)                // {id, app, role, title, sub}
    Q_PROPERTY(QVariantList roles READ roles CONSTANT)                      // {id, title, sub, fallback, picks[]}
    Q_PROPERTY(QVariantMap pulls READ pulls NOTIFY pullsChanged)            // name → {done, total, status}
    Q_PROPERTY(int busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString busyLabel READ busyLabel NOTIFY busyChanged)
    Q_PROPERTY(int revision READ revision NOTIFY configChanged)             // bumps on every switch or model change
    // feature id → on(id), as a property so bindings follow it: `visible: Ai.can["mail.summary"]`
    Q_PROPERTY(QVariantMap can READ can NOTIFY configChanged)

public:
    explicit Ai(QObject *parent = nullptr);
    ~Ai() override;

    bool enabled() const;
    bool online() const { return m_online; }
    bool starting() const { return m_starting; }
    QVariantList models() const { return m_models; }
    QVariantList features() const;
    QVariantList roles() const;
    QVariantMap pulls() const { return m_pulls; }
    int busy() const { return m_jobs.size(); }
    QString busyLabel() const;
    int revision() const { return m_revision; }
    QVariantMap can() const;

    Q_INVOKABLE bool on(const QString &feature) const;          // switched on, its role on, its model here
    Q_INVOKABLE bool wanted(const QString &feature) const;      // switched on (the model may be missing)
    Q_INVOKABLE QString model(const QString &role) const;       // the model chosen for a role
    Q_INVOKABLE bool roleOn(const QString &role) const;
    Q_INVOKABLE bool installed(const QString &name) const;
    Q_INVOKABLE QString label(const QString &name) const;       // "qwen3:8b" → "qwen3 8b"
    Q_INVOKABLE QString roleOf(const QString &feature) const;

    Q_INVOKABLE int chat(const QVariantList &messages, const QVariantMap &opts, const QJSValue &onText, const QJSValue &onDone);
    Q_INVOKABLE int embed(const QStringList &texts, const QJSValue &cb);
    Q_INVOKABLE void cancel(int id);
    Q_INVOKABLE QVariant parse(const QString &text) const;      // JSON out of a reply (fences, prose around it)

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void start();                                   // systemctl --user start ollama
    Q_INVOKABLE void pull(const QString &name);
    Q_INVOKABLE void stopPull(const QString &name);
    Q_INVOKABLE void remove(const QString &name);
    Q_INVOKABLE QString speechTool() const;
    // speech to text with whisper (shade-transcribe): opts {out, lang, translate, label};
    // onProgress({status, done, total, language}); onDone(ok, srtPathOrError). Ai.cancel(id) stops it
    Q_INVOKABLE int transcribe(const QString &media, const QVariantMap &opts, const QJSValue &onProgress, const QJSValue &onDone);                     // shade-transcribe, or ""
    Q_INVOKABLE QVariantList activity() const;                  // every app's job now (the status files)

signals:
    void configChanged();
    void onlineChanged();
    void modelsChanged();
    void pullsChanged();
    void busyChanged();
    void failed(const QString &message);

private:
    struct Job {
        QPointer<QNetworkReply> reply;
        QPointer<QProcess> proc;
        QJSValue onText, onDone;
        double progress = -1;
        QString state;
        QByteArray pending;
        QString text, model, label;
        bool embed = false;
    };
    void readConfig();
    QVariant cfg(const QString &key, const QVariant &fallback = {}) const;
    void send(int id, const QString &path, const QJsonObject &body);
    void finish(int id, bool ok, const QString &error = {});
    void writeStatus();
    void whenOnline(std::function<void()> go);
    QString imageData(const QString &path) const;

    QNetworkAccessManager m_net;
    QFileSystemWatcher m_watch;
    QJsonObject m_cfg;
    QVariantList m_models;
    QVariantMap m_pulls;
    QHash<QString, QPointer<QNetworkReply>> m_pullReplies;
    QHash<QString, QProcess *> m_pullProcs;
    QHash<int, Job> m_jobs;
    QList<std::function<void()>> m_waiting;
    QTimer m_statusBeat;
    int m_next = 1;
    int m_revision = 0;
    bool m_online = false;
    bool m_starting = false;
    QString m_lastModel;
};

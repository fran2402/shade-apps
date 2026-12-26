#include "ai.h"

#include <QBuffer>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QStandardPaths>

namespace {

const QString kHost = QStringLiteral("http://127.0.0.1:11434");

QString settingsPath() { return QDir::homePath() + QStringLiteral("/.config/shade/settings.json"); }

QString statusDir()
{
    QString run = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (run.isEmpty())
        run = QDir::tempPath();
    return run + QStringLiteral("/shade-ai");
}

QString whisperRoot() { return QDir::homePath() + QStringLiteral("/.local/share/shade/ai/whisper"); }

// icon: what the feature does (Phosphor). The sparkle only for what a model suggests for you to take:
// tasks and dates found, reply drafts. The orchid already says it is AI.
struct Feature { const char *id, *app, *role, *title, *sub, *icon; };
// every place a model shows up, by app (Settings → Local AI lists them in this order)
const Feature kFeatures[] = {
    {"shell.ask", "everywhere", "text", "Ask across apps", "super space: mail, calendar, files and notes, with sources", "chat-circle-text"},
    {"index", "everywhere", "embed", "Keep an index", "files, notes and mail, read on this machine for search by meaning", "database"},
    {"mail.summary", "organizer", "text", "Summaries", "when you ask: the summarize chip on top of a long mail or thread", "text-align-left"},
    {"mail.digest", "organizer", "text", "Since this morning", "what came in today, above the list, when you ask", "sun-horizon"},
    {"mail.events", "organizer", "quick", "Events and tasks in mail", "when you ask: dates and tasks in a conversation, to add in one click", "sparkle"},
    {"mail.translate", "organizer", "translate", "Translate mail", "a mail not in English, into English, when you ask", "translate"},
    {"mail.replies", "organizer", "text", "Reply drafts", "when you ask, over the reply; tab takes the ghost text", "sparkle"},
    {"files.meaning", "files", "embed", "Search by meaning", "find files by what is in them, not their name", "list-magnifying-glass"},
    {"edit.ghost", "editor", "text", "Ghost text", "the rest of the sentence; tab takes it", "ghost"},
    {"edit.rewrite", "editor", "text", "Explain and rewrite", "on a selection", "magic-wand"},
    {"pdf.ask", "pdf", "text", "Ask the document", "answers point to the pages they come from", "chat-circle-text"},
    {"photos.tags", "photos", "vision", "Suggested tags", "what is in a photo, as tags you accept", "tag"},
    {"video.subs", "player", "speech", "Subtitles from the audio", "when a video has none in your language", "subtitles"},
    {"video.translate", "player", "translate", "Translate subtitles", "a track into another language", "translate"},
    {"video.moments", "player", "embed", "Find a moment", "search what is said", "waveform"},
};

struct Role { const char *id, *title, *sub, *fallback; QStringList picks; };
const QList<Role> &kRoles()
{
    static const QList<Role> r = {
        {"text", "Text", "summaries, drafts, answers", "qwen3:8b",
         {"qwen3:8b", "qwen3:4b", "qwen3:1.7b", "gemma3:12b", "gemma3:4b", "llama3.1:8b", "phi4-mini:latest", "qwen3:30b-a3b"}},
        // small and fast: what is found on the way (dates and tasks in mail) and never written out at length
        {"quick", "Quick finds", "dates and tasks in mail, in seconds", "qwen3:4b",
         {"qwen3:4b", "qwen3:1.7b", "gemma3:4b", "llama3.2:1b", "qwen3:8b"}},
        // gemma3 answers in plain text and fast; qwen3 4b can't stop thinking without a JSON schema
        {"translate", "Translation", "mail and subtitles into another language", "gemma3:4b",
         {"gemma3:4b", "qwen3:8b", "gemma3:12b", "llama3.1:8b"}},
        {"embed", "Search by meaning", "turns text into something to search", "nomic-embed-text:latest",
         {"nomic-embed-text:latest", "bge-m3:latest"}},
        // gemma3 sees a picture as 256 tokens, qwen2.5vl as ~1100: on the CPU that is 20 s against 27 s,
        // the tags as good (moondream is faster still but its tags are noise)
        {"vision", "Pictures", "what is in a photo", "gemma3:4b",
         {"gemma3:4b", "qwen2.5vl:3b", "qwen2.5vl:7b", "gemma3:12b"}},
        {"speech", "Speech to text", "whisper, for the player", "whisper:large-v3-turbo",
         {"whisper:large-v3-turbo", "whisper:small", "whisper:medium"}},
    };
    return r;
}

// "qwen3" and "qwen3:latest" are the same model to Ollama
QString canon(QString n)
{
    if (!n.contains(QLatin1Char(':')))
        n += QStringLiteral(":latest");
    return n;
}

} // namespace

Ai::Ai(QObject *parent) : QObject(parent)
{
    readConfig();
    // Settings replaces the file rather than writing it: watch again after each change
    connect(&m_watch, &QFileSystemWatcher::fileChanged, this, [this](const QString &path) {
        QTimer::singleShot(150, this, [this, path] {
            if (!m_watch.files().contains(path) && QFileInfo::exists(path))
                m_watch.addPath(path);
            readConfig();
        });
    });
    if (QFileInfo::exists(settingsPath()))
        m_watch.addPath(settingsPath());

    // a job that runs long rewrites its status, so the bar can tell a live one from a crashed app's
    m_statusBeat.setInterval(3000);
    connect(&m_statusBeat, &QTimer::timeout, this, &Ai::writeStatus);
    QTimer::singleShot(0, this, &Ai::refresh);
}

Ai::~Ai()
{
    QFile::remove(statusDir() + QStringLiteral("/%1-%2.json").arg(QCoreApplication::applicationName()).arg(QCoreApplication::applicationPid()));
}

void Ai::readConfig()
{
    QFile f(settingsPath());
    QJsonObject o;
    if (f.open(QIODevice::ReadOnly))
        o = QJsonDocument::fromJson(f.readAll()).object();
    // only the ai.* keys matter here: other pages' changes don't disturb the apps
    QJsonObject mine;
    for (auto it = o.begin(); it != o.end(); ++it)
        if (it.key().startsWith(QLatin1String("ai.")))
            mine.insert(it.key(), it.value());
    if (mine == m_cfg && m_revision > 0)
        return;
    m_cfg = mine;
    m_revision++;
    emit configChanged();
}

QVariant Ai::cfg(const QString &key, const QVariant &fallback) const
{
    const QJsonValue v = m_cfg.value(key);
    return v.isUndefined() || v.isNull() ? fallback : v.toVariant();
}

bool Ai::enabled() const { return cfg(QStringLiteral("ai.enabled"), true).toBool(); }

QVariantList Ai::features() const
{
    QVariantList out;
    for (const Feature &f : kFeatures)
        out << QVariantMap{{"id", QString::fromLatin1(f.id)}, {"app", QString::fromLatin1(f.app)}, {"role", QString::fromLatin1(f.role)},
                           {"title", QString::fromLatin1(f.title)}, {"sub", QString::fromLatin1(f.sub)}, {"icon", QString::fromLatin1(f.icon)}};
    return out;
}

QVariantList Ai::roles() const
{
    QVariantList out;
    for (const Role &r : kRoles())
        out << QVariantMap{{"id", QString::fromLatin1(r.id)}, {"title", QString::fromLatin1(r.title)}, {"sub", QString::fromLatin1(r.sub)},
                           {"fallback", QString::fromLatin1(r.fallback)}, {"picks", r.picks}};
    return out;
}

QString Ai::roleOf(const QString &feature) const
{
    for (const Feature &f : kFeatures)
        if (feature == QLatin1String(f.id))
            return QString::fromLatin1(f.role);
    return QStringLiteral("text");
}

QString Ai::model(const QString &role) const
{
    for (const Role &r : kRoles())
        if (role == QLatin1String(r.id)) {
            // chosen in Settings: that one. Otherwise the usual one, or else one of its picks already here
            const QString chosen = cfg(QStringLiteral("ai.model.") + role).toString();
            if (!chosen.isEmpty())
                return chosen;
            const QString fallback = QString::fromLatin1(r.fallback);
            if (installed(fallback))
                return fallback;
            for (const QString &p : r.picks)
                if (installed(p))
                    return p;
            return fallback;
        }
    return {};
}

bool Ai::roleOn(const QString &role) const { return cfg(QStringLiteral("ai.role.") + role, true).toBool(); }

bool Ai::installed(const QString &name) const
{
    if (name.startsWith(QLatin1String("whisper:")))
        return QFileInfo::exists(whisperRoot() + QStringLiteral("/models/") + name.mid(8) + QStringLiteral("/model.bin"));
    const QString c = canon(name);
    for (const QVariant &m : m_models)
        if (canon(m.toMap().value("name").toString()) == c)
            return true;
    return false;
}

bool Ai::wanted(const QString &feature) const
{
    // ghost text asks the model at every pause in typing: on a CPU that is a lot, so it waits to be asked for
    const bool byDefault = feature != QLatin1String("edit.ghost");
    return enabled() && cfg(QStringLiteral("ai.f.") + feature, byDefault).toBool() && roleOn(roleOf(feature));
}

QVariantMap Ai::can() const
{
    QVariantMap m;
    for (const Feature &f : kFeatures)
        m.insert(QString::fromLatin1(f.id), on(QString::fromLatin1(f.id)));
    return m;
}

bool Ai::on(const QString &feature) const
{
    return wanted(feature) && installed(model(roleOf(feature)));
}

QString Ai::label(const QString &name) const
{
    QString n = name;
    n.remove(QStringLiteral(":latest"));
    n.replace(QLatin1Char(':'), QLatin1Char(' '));
    n.replace(QStringLiteral("-text"), QString());
    return n;
}

QString Ai::busyLabel() const
{
    for (const Job &j : m_jobs)
        if (!j.label.isEmpty())
            return j.label;
    return {};
}

QString Ai::speechTool() const
{
    const QString p = QStandardPaths::findExecutable(QStringLiteral("shade-transcribe"));
    if (!p.isEmpty())
        return p;
    const QString local = QDir::homePath() + QStringLiteral("/.local/bin/shade-transcribe");
    return QFileInfo::exists(local) ? local : QString();
}

// ── the server

void Ai::refresh()
{
    QNetworkRequest req(QUrl(kHost + QStringLiteral("/api/tags")));
    req.setTransferTimeout(4000);
    QNetworkReply *r = m_net.get(req);
    connect(r, &QNetworkReply::finished, this, [this, r] {
        r->deleteLater();
        const bool ok = r->error() == QNetworkReply::NoError;
        if (ok != m_online) {
            m_online = ok;
            if (ok)
                m_starting = false;
            emit onlineChanged();
        }
        if (!ok)
            return;
        const QJsonArray list = QJsonDocument::fromJson(r->readAll()).object().value("models").toArray();
        QVariantList models;
        for (const QJsonValue &v : list) {
            const QJsonObject m = v.toObject();
            const QString fam = m.value("details").toObject().value("family").toString();
            QStringList caps;
            // what a model can do, from its family (asking /api/show for each is 17 round trips)
            if (fam.contains(QLatin1String("bert")))
                caps << QStringLiteral("embedding");
            else
                caps << QStringLiteral("completion");
            if (fam == QLatin1String("qwen25vl") || fam == QLatin1String("gemma3") || fam == QLatin1String("phi2") || fam.contains(QLatin1String("llava"))) {
                // gemma3's 1b has no vision; moondream (phi2) is vision only
                if (!m.value("name").toString().contains(QLatin1String("gemma3:1b")))
                    caps << QStringLiteral("vision");
            }
            models << QVariantMap{{"name", m.value("name").toString()}, {"size", m.value("size").toDouble()}, {"caps", caps},
                                  {"params", m.value("details").toObject().value("parameter_size").toString()}};
        }
        // whisper lives beside Ollama (shade-transcribe): list what is downloaded
        const QDir wd(whisperRoot() + QStringLiteral("/models"));
        for (const QFileInfo &fi : wd.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot)) {
            const QFileInfo bin(fi.absoluteFilePath() + QStringLiteral("/model.bin"));
            if (bin.exists())
                models << QVariantMap{{"name", QStringLiteral("whisper:") + fi.fileName()}, {"size", double(bin.size())},
                                      {"caps", QStringList{QStringLiteral("speech")}}, {"params", QString()}};
        }
        const bool changed = models != m_models;
        m_models = models;
        if (changed) {
            emit modelsChanged();
            m_revision++;
            emit configChanged();   // what is on depends on what is installed
        }
        const auto go = m_waiting;
        m_waiting.clear();
        for (const auto &f : go)
            f();
    });
}

void Ai::start()
{
    if (m_online || m_starting)
        return;
    m_starting = true;
    emit onlineChanged();
    QProcess::startDetached(QStringLiteral("systemctl"), {QStringLiteral("--user"), QStringLiteral("start"), QStringLiteral("ollama.service")});
    // it answers within a second or two; check a few times, then give up
    for (int ms : {800, 1800, 3500, 7000})
        QTimer::singleShot(ms, this, [this] { if (!m_online) refresh(); });
    QTimer::singleShot(9000, this, [this] {
        if (!m_online && m_starting) {
            m_starting = false;
            emit onlineChanged();
            const auto go = m_waiting;
            m_waiting.clear();
            for (const auto &f : go)
                f();
        }
    });
}

// the server sleeps until the first question: start it, then go
void Ai::whenOnline(std::function<void()> go)
{
    if (m_online) {
        go();
        return;
    }
    m_waiting << go;
    start();
}

// ── jobs

QString Ai::imageData(const QString &path) const
{
    QImageReader rd(path);
    rd.setAutoTransform(true);
    const QSize s = rd.size();
    // vision models see ~1 MP at most; smaller is faster and reads the same
    if (s.isValid() && qMax(s.width(), s.height()) > 1024)
        rd.setScaledSize(s.scaled(1024, 1024, Qt::KeepAspectRatio));
    const QImage img = rd.read();
    if (img.isNull())
        return {};
    QByteArray bytes;
    QBuffer buf(&bytes);
    buf.open(QIODevice::WriteOnly);
    img.convertToFormat(QImage::Format_RGB32).save(&buf, "JPEG", 88);
    return QString::fromLatin1(bytes.toBase64());
}

// what QML passes inside a map can stay a QJSValue (arrays, objects): plain variants all the way down
static QVariant plain(const QVariant &v)
{
    if (v.metaType() == QMetaType::fromType<QJSValue>())
        return plain(v.value<QJSValue>().toVariant());
    if (v.metaType().id() == QMetaType::QVariantList) {
        QVariantList out;
        for (const QVariant &x : v.toList())
            out << plain(x);
        return out;
    }
    if (v.metaType().id() == QMetaType::QVariantMap) {
        QVariantMap out;
        const QVariantMap m = v.toMap();
        for (auto it = m.cbegin(); it != m.cend(); ++it)
            out.insert(it.key(), plain(it.value()));
        return out;
    }
    return v;
}

int Ai::chat(const QVariantList &messagesIn, const QVariantMap &optsIn, const QJSValue &onText, const QJSValue &onDone)
{
    const QVariantList messages = plain(messagesIn).toList();
    const QVariantMap opts = plain(optsIn).toMap();
    const int id = m_next++;
    const QString role = opts.value("role", QStringLiteral("text")).toString();
    Job job;
    job.onText = onText;
    job.onDone = onDone;
    job.model = opts.value("model", model(role)).toString();
    job.label = opts.value("label").toString();
    m_jobs.insert(id, job);
    emit busyChanged();
    writeStatus();

    QJsonArray msgs;
    for (const QVariant &v : messages)
        msgs << QJsonObject::fromVariantMap(v.toMap());
    const QStringList images = opts.value("images").toStringList();
    if (!images.isEmpty() && !msgs.isEmpty()) {
        QJsonObject last = msgs.last().toObject();
        QJsonArray imgs;
        for (const QString &p : images) {
            const QString d = imageData(p);
            if (!d.isEmpty())
                imgs << d;
            else
                qWarning("Ai.chat: can't read the picture %s", qPrintable(p));
        }
        last.insert("images", imgs);
        msgs.replace(msgs.size() - 1, last);
    }
    QJsonObject body{{"model", job.model}, {"messages", msgs}, {"stream", true}};
    // thinking models answer straight: the apps want the answer, not the reasoning, and fast
    if (job.model.startsWith(QLatin1String("qwen3")))
        body.insert("think", false);
    if (opts.contains("format"))
        body.insert("format", QJsonValue::fromVariant(opts.value("format")));
    QJsonObject o{{"temperature", opts.value("temperature", 0.3).toDouble()}};
    if (opts.contains("ctx"))
        o.insert("num_ctx", opts.value("ctx").toInt());
    else
        o.insert("num_ctx", 8192);
    if (opts.contains("max"))
        o.insert("num_predict", opts.value("max").toInt());
    body.insert("options", o);
    body.insert("keep_alive", QStringLiteral("5m"));

    if (!enabled()) {
        QTimer::singleShot(0, this, [this, id] { finish(id, false, QStringLiteral("local AI is off")); });
        return id;
    }
    whenOnline([this, id, body] {
        if (!m_jobs.contains(id))
            return;
        if (!m_online) {
            finish(id, false, QStringLiteral("the model server didn't start (systemctl --user status ollama)"));
            return;
        }
        send(id, QStringLiteral("/api/chat"), body);
    });
    return id;
}

int Ai::embed(const QStringList &texts, const QJSValue &cb)
{
    const int id = m_next++;
    Job job;
    job.onDone = cb;
    job.embed = true;
    job.model = model(QStringLiteral("embed"));
    m_jobs.insert(id, job);
    emit busyChanged();
    const QJsonObject body{{"model", job.model}, {"input", QJsonArray::fromStringList(texts)}, {"keep_alive", QStringLiteral("5m")}};
    whenOnline([this, id, body] {
        if (!m_jobs.contains(id))
            return;
        if (!m_online) {
            finish(id, false, QStringLiteral("the model server didn't start"));
            return;
        }
        send(id, QStringLiteral("/api/embed"), body);
    });
    return id;
}

void Ai::send(int id, const QString &path, const QJsonObject &body)
{
    QNetworkRequest req(QUrl(kHost + path));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    QNetworkReply *r = m_net.post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    m_jobs[id].reply = r;
    m_lastModel = m_jobs[id].model;
    writeStatus();
    const bool isEmbed = m_jobs[id].embed;
    if (!isEmbed)
        connect(r, &QNetworkReply::readyRead, this, [this, id, r] {
            auto it = m_jobs.find(id);
            if (it == m_jobs.end())
                return;
            it->pending += r->readAll();
            bool grew = false;
            int nl;
            while ((nl = it->pending.indexOf('\n')) >= 0) {
                const QByteArray line = it->pending.left(nl);
                it->pending.remove(0, nl + 1);
                const QJsonObject o = QJsonDocument::fromJson(line).object();
                if (o.contains("error")) {
                    it->label = o.value("error").toString();
                    continue;
                }
                const QString piece = o.value("message").toObject().value("content").toString();
                if (!piece.isEmpty()) {
                    it->text += piece;
                    grew = true;
                }
            }
            if (grew && it->onText.isCallable()) {
                QJSValue f = it->onText;
                f.call({QJSValue(it->text)});
            }
        });
    connect(r, &QNetworkReply::finished, this, [this, id, r, isEmbed] {
        r->deleteLater();
        auto it = m_jobs.find(id);
        if (it == m_jobs.end())
            return;
        if (r->error() == QNetworkReply::OperationCanceledError)
            return;   // cancel() already answered
        const QByteArray rest = isEmbed ? r->readAll() : QByteArray();
        if (r->error() != QNetworkReply::NoError) {
            QString msg = QJsonDocument::fromJson(rest.isEmpty() ? it->pending : rest).object().value("error").toString();
            finish(id, false, msg.isEmpty() ? r->errorString() : msg);
            return;
        }
        if (isEmbed) {
            const QJsonArray vecs = QJsonDocument::fromJson(rest).object().value("embeddings").toArray();
            QJSValue cb = it->onDone;
            m_jobs.erase(it);
            emit busyChanged();
            writeStatus();
            if (cb.isCallable()) {
                QJSEngine *e = qjsEngine(this);
                cb.call({QJSValue(true), e ? e->toScriptValue(vecs.toVariantList()) : QJSValue()});
            }
            return;
        }
        finish(id, true);
    });
}

void Ai::finish(int id, bool ok, const QString &error)
{
    auto it = m_jobs.find(id);
    if (it == m_jobs.end())
        return;
    QJSValue cb = it->onDone;
    const QString text = ok ? it->text : error;
    if (!ok)
        emit failed(error);
    m_jobs.erase(it);
    emit busyChanged();
    writeStatus();
    if (cb.isCallable())
        cb.call({QJSValue(ok), QJSValue(text)});
}

void Ai::cancel(int id)
{
    auto it = m_jobs.find(id);
    if (it == m_jobs.end())
        return;
    QPointer<QNetworkReply> r = it->reply;
    QPointer<QProcess> p = it->proc;
    m_jobs.erase(it);   // no callback: whoever stopped it already knows
    emit busyChanged();
    writeStatus();
    if (r)
        r->abort();
    if (p)
        p->terminate();
}

QVariant Ai::parse(const QString &text) const
{
    QString t = text.trimmed();
    static const QRegularExpression fence(QStringLiteral("```(?:json)?\\s*([\\s\\S]*?)```"));
    const auto m = fence.match(t);
    if (m.hasMatch())
        t = m.captured(1).trimmed();
    QJsonParseError err;
    QJsonDocument d = QJsonDocument::fromJson(t.toUtf8(), &err);
    if (err.error != QJsonParseError::NoError) {
        // prose around it: the outermost {...} or [...]
        const int a = t.indexOf(QRegularExpression(QStringLiteral("[\\[{]")));
        const int b = qMax(t.lastIndexOf(QLatin1Char('}')), t.lastIndexOf(QLatin1Char(']')));
        if (a >= 0 && b > a)
            d = QJsonDocument::fromJson(t.mid(a, b - a + 1).toUtf8(), &err);
    }
    return err.error == QJsonParseError::NoError ? d.toVariant() : QVariant();
}

// ── speech: shade-transcribe, its progress as JSON lines

int Ai::transcribe(const QString &media, const QVariantMap &optsIn, const QJSValue &onProgress, const QJSValue &onDone)
{
    const QVariantMap opts = plain(optsIn).toMap();
    const int id = m_next++;
    Job job;
    job.onText = onProgress;
    job.onDone = onDone;
    job.model = model(QStringLiteral("speech"));
    job.label = opts.value("label").toString();
    job.state = QStringLiteral("transcribing");
    const QString tool = speechTool();
    if (!enabled() || tool.isEmpty() || !installed(job.model)) {
        m_jobs.insert(id, job);
        const QString why = !enabled() ? QStringLiteral("local AI is off")
                          : tool.isEmpty() ? QStringLiteral("shade-transcribe isn't installed (shade-apps install.sh)")
                          : QStringLiteral("the speech model isn't here yet: Settings → Local AI → Speech to text");
        QTimer::singleShot(0, this, [this, id, why] { finish(id, false, why); });
        return id;
    }
    QStringList args{media, QStringLiteral("--model"), job.model.mid(8)};
    if (opts.contains("out"))
        args << QStringLiteral("--out") << opts.value("out").toString();
    if (!opts.value("lang").toString().isEmpty())
        args << QStringLiteral("--lang") << opts.value("lang").toString();
    if (opts.value("translate").toBool())
        args << QStringLiteral("--translate");
    auto *p = new QProcess(this);
    job.proc = p;
    m_jobs.insert(id, job);
    emit busyChanged();
    writeStatus();
    auto out = std::make_shared<QString>();
    connect(p, &QProcess::readyReadStandardOutput, this, [this, p, id, out] {
        while (p->canReadLine()) {
            const QJsonObject o = QJsonDocument::fromJson(p->readLine()).object();
            auto it = m_jobs.find(id);
            if (o.isEmpty() || it == m_jobs.end())
                continue;
            const double total = o.value("total").toDouble();
            it->progress = total > 0 ? qBound(0.0, o.value("done").toDouble() / total, 1.0) : -1;
            if (o.contains("out"))
                *out = o.value("out").toString();
            QJSValue cb = it->onText;
            writeStatus();
            if (cb.isCallable())
                if (QJSEngine *e = qjsEngine(this)) cb.call({e->toScriptValue(o.toVariantMap())});
        }
    });
    connect(p, &QProcess::finished, this, [this, p, id, out](int code, QProcess::ExitStatus st) {
        p->deleteLater();
        auto it = m_jobs.find(id);
        if (it == m_jobs.end())
            return;     // stopped
        if (st == QProcess::NormalExit && code == 0 && !out->isEmpty()) {
            it->text = *out;
            finish(id, true);
        } else {
            const QString err = QString::fromUtf8(p->readAllStandardError()).trimmed().split(QLatin1Char('\n')).last();
            finish(id, false, err.isEmpty() ? QStringLiteral("the transcription stopped") : err);
        }
    });
    p->start(tool, args);
    return id;
}

// ── what the bar shows: one small file per app while it works

void Ai::writeStatus()
{
    const QString path = statusDir() + QStringLiteral("/%1-%2.json").arg(QCoreApplication::applicationName()).arg(QCoreApplication::applicationPid());
    if (m_jobs.isEmpty()) {
        m_statusBeat.stop();
        QFile::remove(path);
        return;
    }
    QDir().mkpath(statusDir());
    const Job &j = *m_jobs.cbegin();
    QJsonObject o{{"app", QCoreApplication::applicationName()}, {"model", j.model},
                  {"state", !j.state.isEmpty() ? j.state : j.embed ? QStringLiteral("indexing") : QStringLiteral("thinking")},
                  {"label", j.label}, {"t", QDateTime::currentSecsSinceEpoch()}};
    if (j.progress >= 0)
        o.insert("progress", j.progress);
    QFile f(path + QStringLiteral(".tmp"));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
        f.close();
        QFile::remove(path);
        f.rename(path);
    }
    if (!m_statusBeat.isActive())
        m_statusBeat.start();
}

QVariantList Ai::activity() const
{
    QVariantList out;
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    const QDir dir(statusDir());
    for (const QFileInfo &fi : dir.entryInfoList({QStringLiteral("*.json")}, QDir::Files)) {
        QFile f(fi.absoluteFilePath());
        if (!f.open(QIODevice::ReadOnly))
            continue;
        const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
        // a crashed app leaves its file behind: only fresh ones count
        if (now - o.value("t").toInteger() < 20)
            out << o.toVariantMap();
    }
    return out;
}

// ── models: fetch and drop

void Ai::pull(const QString &name)
{
    if (m_pulls.contains(name))
        return;
    m_pulls.insert(name, QVariantMap{{"done", 0.0}, {"total", 0.0}, {"status", QStringLiteral("starting")}});
    emit pullsChanged();

    if (name.startsWith(QLatin1String("whisper:"))) {
        // speech: shade-transcribe installs faster-whisper in its own folder, then the model
        const QString tool = speechTool();
        if (tool.isEmpty()) {
            m_pulls.remove(name);
            emit pullsChanged();
            emit failed(QStringLiteral("shade-transcribe isn't installed (shade-apps install.sh)"));
            return;
        }
        auto *p = new QProcess(this);
        m_pullProcs.insert(name, p);
        connect(p, &QProcess::readyReadStandardOutput, this, [this, p, name] {
            while (p->canReadLine()) {
                const QJsonObject o = QJsonDocument::fromJson(p->readLine()).object();
                if (o.isEmpty())
                    continue;
                m_pulls.insert(name, QVariantMap{{"done", o.value("done").toDouble()}, {"total", o.value("total").toDouble()},
                                                 {"status", o.value("status").toString()}});
                emit pullsChanged();
            }
        });
        connect(p, &QProcess::finished, this, [this, p, name](int code, QProcess::ExitStatus st) {
            p->deleteLater();
            m_pullProcs.remove(name);
            m_pulls.remove(name);
            emit pullsChanged();
            if (st != QProcess::NormalExit || code != 0) {
                const QString err = QString::fromUtf8(p->readAllStandardError()).trimmed().split(QLatin1Char('\n')).last();
                emit failed(QStringLiteral("%1: %2").arg(name, err.isEmpty() ? QStringLiteral("stopped") : err));
            }
            refresh();
        });
        p->start(tool, {QStringLiteral("--setup"), name.mid(8)});
        return;
    }

    whenOnline([this, name] {
        if (!m_online) {
            m_pulls.remove(name);
            emit pullsChanged();
            emit failed(QStringLiteral("the model server didn't start"));
            return;
        }
        QNetworkRequest req(QUrl(kHost + QStringLiteral("/api/pull")));
        req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
        QNetworkReply *r = m_net.post(req, QJsonDocument(QJsonObject{{"model", name}, {"stream", true}}).toJson(QJsonDocument::Compact));
        m_pullReplies.insert(name, r);
        auto buf = std::make_shared<QByteArray>();
        connect(r, &QNetworkReply::readyRead, this, [this, r, name, buf] {
            *buf += r->readAll();
            int nl;
            while ((nl = buf->indexOf('\n')) >= 0) {
                const QJsonObject o = QJsonDocument::fromJson(buf->left(nl)).object();
                buf->remove(0, nl + 1);
                if (o.contains("error")) {
                    emit failed(name + QStringLiteral(": ") + o.value("error").toString());
                    continue;
                }
                QVariantMap p = m_pulls.value(name).toMap();
                p["status"] = o.value("status").toString();
                if (o.contains("total")) {
                    p["total"] = o.value("total").toDouble();
                    p["done"] = o.value("completed").toDouble();
                }
                m_pulls.insert(name, p);
                emit pullsChanged();
            }
        });
        connect(r, &QNetworkReply::finished, this, [this, r, name] {
            r->deleteLater();
            m_pullReplies.remove(name);
            m_pulls.remove(name);
            emit pullsChanged();
            if (r->error() != QNetworkReply::NoError && r->error() != QNetworkReply::OperationCanceledError)
                emit failed(name + QStringLiteral(": ") + r->errorString());
            refresh();
        });
    });
}

void Ai::stopPull(const QString &name)
{
    if (auto r = m_pullReplies.value(name))
        r->abort();
    if (QProcess *p = m_pullProcs.value(name))
        p->terminate();
}

void Ai::remove(const QString &name)
{
    if (name.startsWith(QLatin1String("whisper:"))) {
        QDir(whisperRoot() + QStringLiteral("/models/") + name.mid(8)).removeRecursively();
        refresh();
        return;
    }
    QNetworkRequest req(QUrl(kHost + QStringLiteral("/api/delete")));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    QNetworkReply *r = m_net.sendCustomRequest(req, "DELETE", QJsonDocument(QJsonObject{{"model", name}}).toJson(QJsonDocument::Compact));
    connect(r, &QNetworkReply::finished, this, [this, r, name] {
        r->deleteLater();
        if (r->error() != QNetworkReply::NoError)
            emit failed(name + QStringLiteral(": ") + r->errorString());
        refresh();
    });
}

// shade-ai: the index behind "search by meaning" and "ask across apps" (Settings → Local AI).
//
//   shade-ai index [--json]                       bring the index up to date (files, notes, mail)
//   shade-ai search [--under DIR] [--kind K] [-k N] QUERY      JSON: the closest documents
//   shade-ai ask [--actions JSON] QUESTION        JSON lines: an action picked from JSON (a list of
//                                                 names), or sources, the answer as it comes, done
//   shade-ai stats                                JSON: what the index holds
//   shade-ai clear                                empty it (the next index starts over)
//
// Everything runs on this machine: Ollama on localhost, the index in ~/.local/share/shade/ai.

#include "index.h"

#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QLockFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QProcess>
#include <QRegularExpression>
#include <QJsonArray>
#include <QTextStream>
#include <cstdio>

namespace {

QJsonObject settings()
{
    QFile f(QDir::homePath() + QStringLiteral("/.config/shade/settings.json"));
    return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
}

void emitLine(const QJsonObject &o)
{
    const QByteArray b = QJsonDocument(o).toJson(QJsonDocument::Compact) + '\n';
    fwrite(b.constData(), 1, size_t(b.size()), stdout);
    fflush(stdout);
}

QString label(QString m)
{
    m.remove(QStringLiteral(":latest"));
    m.replace(QLatin1Char(':'), QLatin1Char(' '));
    m.replace(QStringLiteral("-text"), QString());
    return m;
}

// the bar's AI module reads this while the index grows ("nomic-embed indexing 62%")
void status(const QString &model, const QString &state, double progress)
{
    QString run = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (run.isEmpty())
        run = QDir::tempPath();
    const QString dir = run + QStringLiteral("/shade-ai");
    const QString path = dir + QStringLiteral("/shade-ai-%1.json").arg(QCoreApplication::applicationPid());
    if (state.isEmpty()) {
        QFile::remove(path);
        return;
    }
    QDir().mkpath(dir);
    QFile f(path + QStringLiteral(".tmp"));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(QJsonObject{{"app", "shade-ai"}, {"model", model}, {"state", state}, {"progress", progress},
                                          {"t", QDateTime::currentSecsSinceEpoch()}}).toJson(QJsonDocument::Compact));
        f.close();
        QFile::remove(path);
        f.rename(path);
    }
}

QStringList roots()
{
    const QJsonArray a = settings().value("ai.index.roots").toArray();
    QStringList out;
    for (const QJsonValue &v : a)
        out << QString(v.toString()).replace(QRegularExpression(QStringLiteral("^~")), QDir::homePath());
    if (a.isEmpty())
        for (const char *d : {"Documents", "Downloads", "Desktop", "Notes", "Pictures"})
            if (QFileInfo(QDir::homePath() + QLatin1Char('/') + QLatin1String(d)).isDir())
                out << QDir::homePath() + QLatin1Char('/') + QLatin1String(d);
    return out;
}

// how a source reads in a list, and what opens it
QJsonObject describe(const QJsonObject &hit, int n)
{
    const QString kind = hit.value("kind").toString(), uri = hit.value("uri").toString();
    const QJsonObject meta = hit.value("meta").toObject();
    QJsonObject s{{"n", n}, {"kind", kind}, {"title", hit.value("title").toString()}, {"uri", uri}, {"loc", hit.value("loc").toString()},
                  {"score", hit.value("score")}, {"snippet", hit.value("snippet")}};
    if (kind == QLatin1String("mail")) {
        const QDateTime d = QDateTime::fromString(meta.value("date").toString(), Qt::ISODate);
        s.insert("sub", meta.value("from").toString() + QStringLiteral(" · ") + d.toString(QStringLiteral("d MMM")));
        s.insert("app", "organizer");
        s.insert("open", QJsonArray{"shade-organizer", "--message",
                                    meta.value("acct").toString() + QLatin1Char(':') + QString::number(meta.value("uid").toInteger()) + QLatin1Char('@') + meta.value("folder").toString()});
    } else {
        const QFileInfo fi(uri);
        QString dir = fi.absolutePath();
        // the way you know the folder (~/Documents), not where its link points
        for (const QString &r : roots()) {
            const QString canon = QFileInfo(r).canonicalFilePath();
            if (!canon.isEmpty() && canon != r && (dir == canon || dir.startsWith(canon + QLatin1Char('/')))) {
                dir = r + dir.mid(canon.size());
                break;
            }
        }
        dir.replace(QDir::homePath(), QStringLiteral("~"));
        s.insert("sub", dir + (hit.value("loc").toString().startsWith(QLatin1String("page")) ? QStringLiteral(" · ") + hit.value("loc").toString() : QString()));
        s.insert("app", kind == QLatin1String("note") ? "notes" : kind == QLatin1String("picture") ? "photos" : "files");
        s.insert("open", kind == QLatin1String("picture") ? QJsonArray{"shade-photos", uri} : QJsonArray{"xdg-open", uri});
        if (kind == QLatin1String("picture"))
            s.insert("tags", meta.value("tags"));
    }
    return s;
}

QString calendarBlock()
{
    QProcess p;
    const QDate today = QDate::currentDate();
    p.start(QStringLiteral("chroncal"), {QStringLiteral("event"), QStringLiteral("list"), QStringLiteral("--from"), today.addDays(-7).toString(Qt::ISODate),
                                         QStringLiteral("--to"), today.addDays(70).toString(Qt::ISODate), QStringLiteral("-o"), QStringLiteral("json")});
    if (!p.waitForFinished(15000))
        return {};
    const QJsonArray evs = QJsonDocument::fromJson(p.readAllStandardOutput()).array();
    QStringList lines;
    for (const QJsonValue &v : evs) {
        const QJsonObject e = v.toObject();
        const bool allDay = e.value("all_day").toBool();
        const QDateTime a = QDateTime::fromString(e.value("start_time").toString(), Qt::ISODate).toLocalTime();
        const QDateTime b = QDateTime::fromString(e.value("end_time").toString(), Qt::ISODate).toLocalTime();
        lines << (allDay ? a.toString(QStringLiteral("ddd d MMM")) + QStringLiteral(" (all day)")
                         : a.toString(QStringLiteral("ddd d MMM HH:mm")) + QStringLiteral("–") + b.toString(QStringLiteral("HH:mm")))
                     + QStringLiteral(": ") + e.value("title").toString();
        if (lines.size() >= 140)
            break;
    }
    return lines.join(QLatin1Char('\n'));
}

// one JSON answer from a model, waited for
QJsonObject chatJson(const QString &model, const QString &system, const QString &user, const QJsonObject &schema, int max)
{
    const QJsonObject body{{"model", model}, {"stream", false}, {"think", false}, {"keep_alive", "10m"}, {"format", schema},
                           {"options", QJsonObject{{"temperature", 0.1}, {"num_predict", max}}},
                           {"messages", QJsonArray{QJsonObject{{"role", "system"}, {"content", system}}, QJsonObject{{"role", "user"}, {"content", user}}}}};
    QNetworkAccessManager net;
    QNetworkRequest req(QUrl(QStringLiteral("http://127.0.0.1:11434/api/chat")));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    QNetworkReply *r = net.post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    QEventLoop loop;
    QObject::connect(r, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    loop.exec();
    r->deleteLater();
    if (r->error() != QNetworkReply::NoError)
        return {};
    const QString c = QJsonDocument::fromJson(r->readAll()).object().value("message").toObject().value("content").toString();
    return QJsonDocument::fromJson(c.toUtf8()).object();
}

int ask(Index &index, const QString &question, const QStringList &actions)
{
    QElapsedTimer clock;
    clock.start();
    const QJsonObject cfg = settings();
    const QString model = cfg.value("ai.model.text").toString(QStringLiteral("qwen3:8b"));

    // a command for the computer ("turn off wifi"): the text model (thinking off, and loaded for the
    // answer anyway; the quick one only thinks) picks it from the list it was given; the caller
    // shows it and does it only when you say so
    // and whether it is about the user's own things at all: general knowledge ("what is 2+2") is
    // answered without reading mail and files into the prompt (that is most of the time on the CPU)
    status(model, QStringLiteral("thinking"), -1);
    QJsonArray choices = QJsonArray::fromStringList(actions);
    choices << QStringLiteral("none");
    const QJsonObject schema{{"type", "object"}, {"required", QJsonArray{"action", "about"}},
                             {"properties", QJsonObject{{"action", QJsonObject{{"type", "string"}, {"enum", choices}}},
                                                        {"about", QJsonObject{{"type", "string"}, {"enum", QJsonArray{"mine", "general"}}}}}}};
    const QJsonObject route = chatJson(model, QStringLiteral(
        "You route a line typed into the computer's search. action: if it asks the computer to do one of the listed actions "
        "(in any words: \"turn off wifi\" is \"Wi-Fi off\"), that action, else \"none\". about: \"mine\" if answering needs the user's own "
        "mail, calendar, files, notes or pictures (deadlines, appointments, what someone sent, their documents), \"general\" for general "
        "knowledge, arithmetic or definitions. JSON only."),
        QStringLiteral("Actions: ") + (actions.isEmpty() ? QStringLiteral("(none)") : actions.join(QStringLiteral("; "))) + QStringLiteral("\nTyped: ") + question,
        schema, 40);
    const QString pick = route.value("action").toString();
    if (actions.contains(pick)) {
        status({}, {}, 0);
        emitLine(QJsonObject{{"type", "action"}, {"action", pick}, {"model", label(model)}, {"seconds", clock.elapsed() / 100 / 10.0}});
        return 0;
    }
    // the model alone misfiles some ("when is the deadline for…" as general): something in the index
    // that matches closely keeps it the user's
    const QJsonArray found = index.search(question, 10);
    const bool general = route.value("about").toString() == QLatin1String("general")
                      && (found.isEmpty() || found[0].toObject().value("score").toDouble() < 0.65);

    const QJsonArray hits = general ? QJsonArray() : found;
    QJsonArray sources, also;
    QString context;
    int n = 0;
    for (const QJsonValue &v : hits) {
        const QJsonObject h = v.toObject();
        // the closest few go to the model; the rest are listed as "also found"
        if (n < 6 && h.value("score").toDouble() > 0.45) {
            n++;
            const QJsonObject s = describe(h, n);
            sources << s;
            context += QStringLiteral("[%1] %2: %3 (%4)\n%5\n\n").arg(n).arg(h.value("kind").toString(), h.value("title").toString(),
                                                                       s.value("sub").toString(), h.value("text").toString().left(1800));
        } else if (also.size() < 4) {
            also << describe(h, 0);
        }
    }
    const QString cal = general ? QString() : calendarBlock();
    const int calN = cal.isEmpty() ? 0 : ++n;
    if (calN) {
        sources << QJsonObject{{"n", calN}, {"kind", "calendar"}, {"title", "your calendar"}, {"sub", "the next ten weeks"}, {"app", "organizer"},
                               {"open", QJsonArray{"shade-organizer", "--calendar"}}};
        context += QStringLiteral("[%1] calendar: the user's events, last week to ten weeks ahead\n%2\n\n").arg(calN).arg(cal);
    }
    emitLine(QJsonObject{{"type", "sources"}, {"sources", sources}, {"model", label(model)}});

    const QString today = QDateTime::currentDateTime().toString(QStringLiteral("dddd d MMMM yyyy, HH:mm"));
    const QString system = QStringLiteral(
        "You answer questions typed into the computer's search, mostly about the user's own mail, calendar, files, notes and pictures. Everything runs on their machine. "
        "Use only the numbered sources below. After each fact, cite its source as [n]. Be brief and concrete: one to three sentences, "
        "dates written out with the weekday. When the question asks whether the user is free, check the calendar source for that day "
        "and say what else is on it. If the question is about the user's own things and the sources don't answer it, say plainly that you "
        "couldn't find it. If it is general knowledge or arithmetic (\"what is 2+2\", \"how far is the moon\"), answer it directly from what "
        "you know, without citations. Today is %1.").arg(today);
    const QJsonObject body{{"model", model}, {"stream", true}, {"think", false}, {"keep_alive", "10m"},
                           {"options", QJsonObject{{"temperature", 0.2}, {"num_ctx", 12288}}},
                           {"messages", QJsonArray{QJsonObject{{"role", "system"}, {"content", system}},
                                                   QJsonObject{{"role", "user"}, {"content", (general ? QString() : QStringLiteral("Sources:\n\n") + context) + QStringLiteral("Question: ") + question}}}}};
    QNetworkAccessManager net;
    QNetworkRequest req(QUrl(QStringLiteral("http://127.0.0.1:11434/api/chat")));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    QNetworkReply *r = net.post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    QByteArray pending;
    QString text;
    QObject::connect(r, &QNetworkReply::readyRead, [&] {
        pending += r->readAll();
        int nl;
        bool grew = false;
        while ((nl = pending.indexOf('\n')) >= 0) {
            const QJsonObject o = QJsonDocument::fromJson(pending.left(nl)).object();
            pending.remove(0, nl + 1);
            const QString piece = o.value("message").toObject().value("content").toString();
            if (!piece.isEmpty()) {
                text += piece;
                grew = true;
            }
        }
        if (grew)
            emitLine(QJsonObject{{"type", "text"}, {"text", text}});
    });
    QEventLoop loop;
    QObject::connect(r, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    loop.exec();
    status({}, {}, 0);
    if (r->error() != QNetworkReply::NoError) {
        emitLine(QJsonObject{{"type", "error"}, {"message", r->errorString()}});
        return 1;
    }
    emitLine(QJsonObject{{"type", "done"}, {"text", text}, {"also", also}, {"seconds", clock.elapsed() / 100 / 10.0}});
    return 0;
}

} // namespace

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("shade-ai"));
    QCommandLineParser args;
    args.setApplicationDescription(QStringLiteral("shade's local AI index: search by meaning, ask across apps"));
    args.addHelpOption();
    args.addPositionalArgument(QStringLiteral("command"), QStringLiteral("index | search | ask | stats | clear"));
    QCommandLineOption under(QStringLiteral("under"), QStringLiteral("only files below this folder (indexed first)"), QStringLiteral("dir"));
    QCommandLineOption kind(QStringLiteral("kind"), QStringLiteral("file, note or mail (repeatable)"), QStringLiteral("kind"));
    QCommandLineOption count(QStringLiteral("k"), QStringLiteral("how many results"), QStringLiteral("n"), QStringLiteral("12"));
    QCommandLineOption json(QStringLiteral("json"), QStringLiteral("progress as JSON lines"));
    QCommandLineOption acts(QStringLiteral("actions"), QStringLiteral("ask: a JSON list of actions the question may name"), QStringLiteral("json"));
    args.addOptions({under, kind, count, json, acts});
    args.process(app);
    const QStringList pos = args.positionalArguments();
    const QString cmd = pos.value(0);
    const QString text = pos.mid(1).join(QLatin1Char(' '));

    if (!settings().value("ai.enabled").toBool(true) && cmd != QLatin1String("stats") && cmd != QLatin1String("clear")) {
        emitLine(QJsonObject{{"type", "error"}, {"message", "local AI is off (Settings → Local AI)"}});
        return 2;
    }
    Index index;
    if (!index.open()) {
        emitLine(QJsonObject{{"type", "error"}, {"message", index.error()}});
        return 1;
    }
    const QString model = index.embedModel();

    if (cmd == QLatin1String("stats")) {
        emitLine(index.stats());
        return 0;
    }
    if (cmd == QLatin1String("clear")) {
        index.clear();
        return 0;
    }
    if (cmd == QLatin1String("index")) {
        QLockFile lock(QDir::homePath() + QStringLiteral("/.local/share/shade/ai/index.lock"));
        if (!lock.tryLock(0)) {
            emitLine(QJsonObject{{"type", "error"}, {"message", "the index is being updated already"}});
            return 3;
        }
        const bool asJson = args.isSet(json);
        const QJsonObject cfg = settings();
        const int months = cfg.value("ai.f.index").toBool(true) ? cfg.value("ai.index.mailMonths").toInt(12) : 0;
        const bool ok = index.update(roots(), cfg.value("ai.index.mail").toBool(true) ? months : 0, [&](const QString &stage, int done, int total) {
            const double p = total > 0 ? double(done) / total : 1;
            status(model, QStringLiteral("indexing"), p);
            if (asJson)
                emitLine(QJsonObject{{"type", "progress"}, {"stage", stage}, {"done", done}, {"total", total}});
        });
        status({}, {}, 0);
        if (!ok) {
            emitLine(QJsonObject{{"type", "error"}, {"message", index.error()}});
            return 1;
        }
        emitLine(QJsonObject{{"type", "done"}, {"stats", index.stats()}});
        return 0;
    }
    if (cmd == QLatin1String("search")) {
        if (args.isSet(under)) {
            // a folder outside the index's roots: read it now (only what changed since last time)
            QLockFile lock(QDir::homePath() + QStringLiteral("/.local/share/shade/ai/index.lock"));
            if (lock.tryLock(2000)) {
                index.updateFiles({args.value(under)}, [&](const QString &, int done, int total) {
                    if (total > 0 && done % 4 == 0) {
                        status(model, QStringLiteral("indexing"), double(done) / total);
                        emitLine(QJsonObject{{"type", "progress"}, {"done", done}, {"total", total}});
                    }
                }, 5000);
                status({}, {}, 0);
            }
        }
        QElapsedTimer clock;
        clock.start();
        const QJsonArray hits = index.search(text, args.value(count).toInt(), args.value(under), args.values(kind));
        QJsonArray out;
        for (int i = 0; i < hits.size(); i++) {
            QJsonObject s = describe(hits[i].toObject(), i + 1);
            out << s;
        }
        emitLine(QJsonObject{{"type", "results"}, {"results", out}, {"seconds", clock.elapsed() / 100 / 10.0}, {"stats", index.stats()}});
        return 0;
    }
    if (cmd == QLatin1String("ask")) {
        QStringList a;
        for (const QJsonValue &v : QJsonDocument::fromJson(args.value(acts).toUtf8()).array())
            a << v.toString();
        return ask(index, text, a);
    }

    args.showHelp(1);
}

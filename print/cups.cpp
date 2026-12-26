#include "cups.h"
#include "pages.h"

#include <QFile>
#include <QJSEngine>
#include <QCoreApplication>
#include <QPointer>
#include <QTemporaryDir>
#include <QThread>
#include <QUrl>
#include <cups/adminutil.h>
#include <cups/cups.h>
#include <functional>
#include <memory>

static QString str(const char *s) { return QString::fromUtf8(s); }

// ── talking to cupsd

using Http = std::unique_ptr<http_t, decltype(&httpClose)>;
static Http connect_()
{
    // never a password prompt on some terminal: who may not, is told so
    cupsSetPasswordCB2([](const char *, http_t *, const char *, const char *, void *) -> const char * { return nullptr; }, nullptr);
    return Http(httpConnect2(cupsServer(), ippPort(), nullptr, AF_UNSPEC, cupsEncryption(), 1, 4000, nullptr), httpClose);
}

static QString wrong()
{
    switch (cupsLastError()) {
    case IPP_STATUS_ERROR_NOT_AUTHENTICATED:
    case IPP_STATUS_ERROR_NOT_AUTHORIZED:
    case IPP_STATUS_ERROR_FORBIDDEN:
        return QStringLiteral("Your account does not have permission to manage printers. It must be in the “wheel” group.");
    case IPP_STATUS_ERROR_NOT_FOUND:
        return QStringLiteral("The printer or job no longer exists.");
    case IPP_STATUS_ERROR_SERVICE_UNAVAILABLE:
        return QStringLiteral("The print service is not running.");
    default:
        return str(cupsLastErrorString());
    }
}

static QVariantMap read(ipp_t *ipp, ipp_attribute_t *&a);

static QVariant valueOf(ipp_attribute_t *a, int i)
{
    switch (ippGetValueTag(a)) {
    case IPP_TAG_INTEGER:
    case IPP_TAG_ENUM: return ippGetInteger(a, i);
    case IPP_TAG_BOOLEAN: return bool(ippGetBoolean(a, i));
    case IPP_TAG_DATE: return qint64(ippDateToTime(ippGetDate(a, i)));
    case IPP_TAG_RANGE: {
        int hi = 0;
        const int lo = ippGetRange(a, i, &hi);
        return QVariantList{lo, hi};
    }
    case IPP_TAG_RESOLUTION: {
        ipp_res_t u;
        int y = 0;
        const int x = ippGetResolution(a, i, &y, &u);
        const char *unit = u == IPP_RES_PER_INCH ? "dpi" : "dpcm";
        return x == y ? QStringLiteral("%1%2").arg(x).arg(str(unit)) : QStringLiteral("%1x%2%3").arg(x).arg(y).arg(str(unit));
    }
    case IPP_TAG_BEGIN_COLLECTION: {
        ipp_t *col = ippGetCollection(a, i);
        ipp_attribute_t *c = ippFirstAttribute(col);
        return read(col, c);
    }
    default: return str(ippGetString(a, i, nullptr));
    }
}

// lists that are lists even when a printer names only one
static bool plural(const QString &name)
{
    return name.endsWith(QLatin1String("-supported")) || name.endsWith(QLatin1String("-ready")) || name.startsWith(QLatin1String("marker-"))
        || name.endsWith(QLatin1String("-reasons"));
}

// the attributes from `a` up to the next group
static QVariantMap read(ipp_t *ipp, ipp_attribute_t *&a)
{
    QVariantMap m;
    for (; a && ippGetName(a); a = ippNextAttribute(ipp)) {
        const QString name = str(ippGetName(a));
        const int n = ippGetCount(a);
        const ipp_tag_t t = ippGetValueTag(a);
        if (t == IPP_TAG_NOVALUE || t == IPP_TAG_UNKNOWN || t == IPP_TAG_UNSUPPORTED_VALUE)
            continue;
        if (n == 1 && (!plural(name) || t == IPP_TAG_BOOLEAN) && !m.contains(name)) {
            m.insert(name, valueOf(a, 0));
            continue;
        }
        QVariantList l;
        for (int i = 0; i < n; ++i)
            l << valueOf(a, i);
        m.insert(name, l);
    }
    return m;
}

static QVariantList readAll(ipp_t *ipp, ipp_tag_t group)
{
    QVariantList out;
    for (ipp_attribute_t *a = ippFirstAttribute(ipp); a; a = a ? ippNextAttribute(ipp) : nullptr) {
        if (ippGetGroupTag(a) != group || !ippGetName(a))
            continue;
        out << read(ipp, a);
    }
    return out;
}

static QByteArray printerUri(const QString &name)
{
    char uri[HTTP_MAX_URI];
    httpAssembleURIf(HTTP_URI_CODING_ALL, uri, sizeof uri, "ipp", nullptr, "localhost", 0, "/printers/%s", name.toUtf8().constData());
    return uri;
}

static ipp_t *request(ipp_op_t op, const QString &printer = {})
{
    ipp_t *r = ippNewRequest(op);
    if (!printer.isEmpty())
        ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_URI, "printer-uri", nullptr, printerUri(printer).constData());
    ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_NAME, "requesting-user-name", nullptr, cupsUser());
    return r;
}

using Ipp = std::unique_ptr<ipp_t, decltype(&ippDelete)>;
static Ipp send(http_t *http, ipp_t *r, const char *path = "/")
{
    return Ipp(cupsDoRequest(http, r, path), ippDelete);
}
static QString change(ipp_t *r)
{
    const Http http = connect_();
    if (!http) {
        ippDelete(r);
        return QStringLiteral("The print service is not running.");
    }
    send(http.get(), r, "/admin/");
    return cupsLastError() <= IPP_STATUS_OK_EVENTS_COMPLETE ? QString() : wrong();
}

// ── the object

Cups::Cups(QObject *parent) : QObject(parent)
{
    m_timer.setInterval(2000);
    connect(&m_timer, &QTimer::timeout, this, &Cups::refresh);
}

void Cups::setWatching(bool on)
{
    if (on == m_timer.isActive())
        return;
    if (on) {
        m_timer.start();
        refresh();
    } else
        m_timer.stop();
    emit watchingChanged();
}

// `work` on a thread, then cb(error, value) back here
void Cups::ask(std::function<Answer()> work, const QJSValue &cb, bool changes)
{
    QPointer<Cups> me(this);
    auto answer = std::make_shared<Answer>();
    QThread *t = QThread::create([work, answer] { *answer = work(); });
    connect(t, &QThread::finished, this, [me, answer, cb, changes, t] {
        t->deleteLater();
        if (!me)
            return;
        if (cb.isCallable()) {
            QJSEngine *js = qjsEngine(me);
            const QJSValue r = cb.call({QJSValue(answer->error), js ? js->toScriptValue(answer->value) : QJSValue()});
            if (r.isError())
                qWarning("%s", qPrintable(r.toString()));
        }
        if (changes)
            me->refresh();
    });
    t->start();
}

static bool ours(const QVariantMap &p) { return p.value(QStringLiteral("device-uri")).toString().startsWith(QLatin1String("shade:")); }

void Cups::refresh()
{
    if (m_busy) {
        m_again = true;
        return;
    }
    m_busy = true;
    struct State { bool running = false; QVariantList printers, jobs, finished; };
    auto s = std::make_shared<State>();
    QThread *t = QThread::create([s] {
        const Http http = connect_();
        if (!http)
            return;
        s->running = true;
        static const char *const want[] = {"printer-name", "printer-info", "printer-location", "printer-make-and-model", "printer-state",
            "printer-state-reasons", "printer-state-message", "printer-is-accepting-jobs", "device-uri", "queued-job-count", "printer-type",
            "marker-names", "marker-levels", "marker-colors", "marker-types", "marker-low-levels", "color-supported", "media-ready"};
        ipp_t *r = request(IPP_OP_CUPS_GET_PRINTERS);
        ippAddStrings(r, IPP_TAG_OPERATION, IPP_TAG_KEYWORD, "requested-attributes", sizeof want / sizeof *want, nullptr, want);
        QStringList hidden;
        if (const Ipp a = send(http.get(), r))
            for (const QVariant &p : readAll(a.get(), IPP_TAG_PRINTER)) {
                const QVariantMap m = p.toMap();
                if (ours(m))
                    hidden << m.value(QStringLiteral("printer-name")).toString();
                else
                    s->printers << m;
            }
        static const char *const wantJob[] = {"job-id", "job-name", "job-state", "job-state-reasons", "job-printer-uri", "job-printer-state-message",
            "job-originating-user-name", "time-at-creation", "time-at-completed", "job-k-octets", "job-media-sheets-completed", "copies"};
        for (const bool done : {false, true}) {
            r = request(IPP_OP_GET_JOBS);
            ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_URI, "printer-uri", nullptr, "ipp://localhost/");
            ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_KEYWORD, "which-jobs", nullptr, done ? "completed" : "not-completed");
            if (done)
                ippAddInteger(r, IPP_TAG_OPERATION, IPP_TAG_INTEGER, "limit", 40);
            ippAddStrings(r, IPP_TAG_OPERATION, IPP_TAG_KEYWORD, "requested-attributes", sizeof wantJob / sizeof *wantJob, nullptr, wantJob);
            if (const Ipp a = send(http.get(), r))
                for (const QVariant &j : readAll(a.get(), IPP_TAG_JOB)) {
                    QVariantMap m = j.toMap();
                    const QString printer = QUrl(m.value(QStringLiteral("job-printer-uri")).toString()).path().section(QLatin1Char('/'), -1);
                    if (hidden.contains(printer))
                        continue;                      // on its way to the dialog
                    m.insert(QStringLiteral("printer"), printer);
                    (done ? s->finished : s->jobs) << m;
                }
        }
    });
    connect(t, &QThread::finished, this, [this, s, t] {
        t->deleteLater();
        const bool same = m_ready && m_running == s->running && m_printers == s->printers && m_jobs == s->jobs && m_finished == s->finished;
        m_busy = false;
        m_ready = true;
        m_running = s->running;
        m_printers = s->printers;
        m_jobs = s->jobs;
        m_finished = s->finished;
        if (!same)
            emit changed();
        if (std::exchange(m_again, false))
            refresh();
    });
    t->start();
}

// ── printing

void Cups::caps(const QString &printer, const QJSValue &cb)
{
    ask([printer]() -> Answer {
        const Http http = connect_();
        if (!http)
            return {QStringLiteral("The print service is not running."), {}};
        ipp_t *r = request(IPP_OP_GET_PRINTER_ATTRIBUTES, printer);
        static const char *const want[] = {"printer-description", "job-template", "media-col-database"};
        ippAddStrings(r, IPP_TAG_OPERATION, IPP_TAG_KEYWORD, "requested-attributes", 3, nullptr, want);
        const Ipp a = send(http.get(), r, "/");
        const QVariantList all = a ? readAll(a.get(), IPP_TAG_PRINTER) : QVariantList();
        if (all.isEmpty())
            return {wrong(), {}};
        QVariantMap m = all.first().toMap(), user;
        if (cups_dest_t *d = cupsGetNamedDest(http.get(), printer.toUtf8().constData(), nullptr)) {
            for (const char *o : {"media", "media-source", "media-type", "sides", "print-color-mode", "print-quality", "number-up", "print-scaling", "output-bin", "finishings"})
                if (const char *v = cupsGetOption(o, d->num_options, d->options))
                    user.insert(str(o), str(v));
            cupsFreeDests(1, d);
        }
        m.insert(QStringLiteral("user"), user);
        return {{}, m};
    }, cb);
}

// this person's own, in ~/.cups/lpoptions, where `lp` finds them too. "" takes one out
void Cups::setDefaults(const QString &printer, const QVariantMap &options, const QJSValue &cb)
{
    ask([printer, options]() -> Answer {
        const Http http = connect_();
        cups_dest_t *dests = nullptr;
        const int n = cupsGetDests2(http.get(), &dests);
        cups_dest_t *d = cupsGetDest(printer.toUtf8().constData(), nullptr, n, dests);
        QString e;
        if (!d)
            e = QStringLiteral("The printer no longer exists.");
        else {
            for (auto i = options.begin(); i != options.end(); ++i)
                d->num_options = i->toString().isEmpty()
                    ? cupsRemoveOption(i.key().toUtf8().constData(), d->num_options, &d->options)
                    : cupsAddOption(i.key().toUtf8().constData(), i->toString().toUtf8().constData(), d->num_options, &d->options);
            if (cupsSetDests2(http.get(), n, dests) < 0)
                e = wrong();
        }
        cupsFreeDests(n, dests);
        return {e, {}};
    }, cb);
}

QString Cups::printNow(const QString &printer, const QString &file, const QString &title, const QVariantMap &options, const QVariantMap &how)
{
    if (!how.isEmpty()) {
        QTemporaryDir dir;                             // mode 0700
        const QString ready = dir.filePath(QStringLiteral("document.pdf"));
        if (const QString e = dir.isValid() ? Pages::arrange(file, ready, how) : dir.errorString(); !e.isEmpty())
            return e;
        return printNow(printer, ready, title, options, {});
    }
    const Http http = connect_();
    if (!http)
        return QStringLiteral("The print service is not running.");
    cups_option_t *o = nullptr;
    int n = 0;
    for (auto i = options.begin(); i != options.end(); ++i)
        if (!i->toString().isEmpty())
            n = cupsAddOption(i.key().toUtf8().constData(), i->toString().toUtf8().constData(), n, &o);
    // what a job doesn't say, CUPS takes from the printer; the person's own defaults were already in the dialog
    const int id = cupsPrintFile2(http.get(), printer.toUtf8().constData(), QFile::encodeName(file).constData(), title.toUtf8().constData(), n, o);
    const QString e = id ? QString() : wrong();
    cupsFreeOptions(n, o);
    return e;
}

void Cups::print(const QString &printer, const QString &file, const QString &title, const QVariantMap &options, const QVariantMap &how, const QJSValue &cb)
{
    ask([=]() -> Answer { return {printNow(printer, file, title, options, how), {}}; }, cb, true);
}

void Cups::job(int id, const QString &what, const QJSValue &cb)
{
    ask([id, what]() -> Answer {
        const ipp_op_t op = what == QLatin1String("hold") ? IPP_OP_HOLD_JOB : what == QLatin1String("release") ? IPP_OP_RELEASE_JOB
                          : what == QLatin1String("restart") ? IPP_OP_RESTART_JOB : IPP_OP_CANCEL_JOB;
        const Http http = connect_();
        if (!http)
            return {QStringLiteral("The print service is not running."), {}};
        ipp_t *r = ippNewRequest(op);
        ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_URI, "job-uri", nullptr, QStringLiteral("ipp://localhost/jobs/%1").arg(id).toUtf8().constData());
        ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_NAME, "requesting-user-name", nullptr, cupsUser());
        send(http.get(), r, "/jobs/");
        return {cupsLastError() <= IPP_STATUS_OK_EVENTS_COMPLETE ? QString() : wrong(), {}};
    }, cb, true);
}

// ── adding and changing printers

static void found(const char *cls, const char *id, const char *info, const char *model, const char *uri, const char *location, void *data)
{
    const QString u = str(uri);
    if (!u.contains(QLatin1Char(':')) || u.startsWith(QLatin1String("shade:")))
        return;                    // "socket", "lpd" …: a way to reach a printer, not one
    (*static_cast<std::function<void(QVariantMap)> *>(data))({{QStringLiteral("class"), str(cls)}, {QStringLiteral("id"), str(id)},
        {QStringLiteral("info"), str(info)}, {QStringLiteral("model"), str(model)}, {QStringLiteral("uri"), u}, {QStringLiteral("location"), str(location)}});
}

void Cups::search()
{
    if (m_searching)
        return;
    m_searching = true;
    m_devices.clear();
    emit devicesChanged();
    QPointer<Cups> me(this);
    QThread *t = QThread::create([me] {
        std::function<void(QVariantMap)> each = [me](const QVariantMap &d) {
            QMetaObject::invokeMethod(qApp, [me, d] {
                if (!me)
                    return;
                for (const QVariant &o : std::as_const(me->m_devices))
                    if (o.toMap().value(QStringLiteral("uri")) == d.value(QStringLiteral("uri")))
                        return;
                me->m_devices << d;
                emit me->devicesChanged();
            });
        };
        if (const Http http = connect_())
QT_WARNING_PUSH QT_WARNING_DISABLE_DEPRECATED        // CUPS 3 will look for printers another way
            cupsGetDevices(http.get(), 12, CUPS_INCLUDE_ALL, CUPS_EXCLUDE_NONE, found, &each);
QT_WARNING_POP
    });
    connect(t, &QThread::finished, this, [this, t] {
        t->deleteLater();
        m_searching = false;
        emit devicesChanged();
    });
    t->start();
}

void Cups::drivers(const QString &make, const QJSValue &cb)
{
    ask([make]() -> Answer {
        const Http http = connect_();
        if (!http)
            return {QStringLiteral("The print service is not running."), {}};
        ipp_t *r = request(IPP_OP_CUPS_GET_PPDS);
        if (!make.isEmpty())
            ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_TEXT, "ppd-make", nullptr, make.toUtf8().constData());
        const Ipp a = send(http.get(), r);
        if (cupsLastError() == IPP_STATUS_ERROR_NOT_FOUND)
            return {{}, QVariantList()};
        return a ? Answer{{}, readAll(a.get(), IPP_TAG_PRINTER)} : Answer{wrong(), {}};
    }, cb);
}

void Cups::add(const QVariantMap &p, const QJSValue &cb)
{
    const auto of = [&p](const char *k) { return p.value(QString::fromLatin1(k)).toString().toUtf8(); };
    const QString name = p.value(QStringLiteral("name")).toString();
    const QByteArray uri = of("uri"), driver = of("driver"), info = of("info"), location = of("location");
    ask([=]() -> Answer {
        ipp_t *r = request(IPP_OP_CUPS_ADD_MODIFY_PRINTER, name);
        ippAddString(r, IPP_TAG_OPERATION, IPP_TAG_NAME, "ppd-name", nullptr, driver.constData());
        ippAddString(r, IPP_TAG_PRINTER, IPP_TAG_URI, "device-uri", nullptr, uri.constData());
        ippAddString(r, IPP_TAG_PRINTER, IPP_TAG_TEXT, "printer-info", nullptr, info.constData());
        ippAddString(r, IPP_TAG_PRINTER, IPP_TAG_TEXT, "printer-location", nullptr, location.constData());
        ippAddInteger(r, IPP_TAG_PRINTER, IPP_TAG_ENUM, "printer-state", IPP_PSTATE_IDLE);
        ippAddBoolean(r, IPP_TAG_PRINTER, "printer-is-accepting-jobs", 1);
        ippAddBoolean(r, IPP_TAG_PRINTER, "printer-is-shared", 0);
        return {change(r), {}};
    }, cb, true);
}

void Cups::describe(const QString &printer, const QString &info, const QString &location, const QJSValue &cb)
{
    ask([=]() -> Answer {
        ipp_t *r = request(IPP_OP_CUPS_ADD_MODIFY_PRINTER, printer);
        ippAddString(r, IPP_TAG_PRINTER, IPP_TAG_TEXT, "printer-info", nullptr, info.toUtf8().constData());
        ippAddString(r, IPP_TAG_PRINTER, IPP_TAG_TEXT, "printer-location", nullptr, location.toUtf8().constData());
        return {change(r), {}};
    }, cb, true);
}

void Cups::remove(const QString &printer, const QJSValue &cb)
{
    ask([printer]() -> Answer { return {change(request(IPP_OP_CUPS_DELETE_PRINTER, printer)), {}}; }, cb, true);
}

void Cups::pause(const QString &printer, bool on, const QJSValue &cb)
{
    ask([printer, on]() -> Answer { return {change(request(on ? IPP_OP_PAUSE_PRINTER : IPP_OP_RESUME_PRINTER, printer)), {}}; }, cb, true);
}

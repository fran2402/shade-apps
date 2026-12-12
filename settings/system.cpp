#include "system.h"

#include <QClipboard>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusVariant>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QJSEngine>
#include <QJsonDocument>
#include <QProcess>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QSysInfo>
#include <QTimer>
#include <QUrl>

Sys::Sys(QObject *parent) : QObject(parent) {}

QString Sys::home() const { return QDir::homePath(); }

QString Sys::shadeDir() const
{
    const QString env = qEnvironmentVariable("SHADE_DIR");
    return env.isEmpty() ? QDir::homePath() + QStringLiteral("/.config/quickshell/shade") : env;
}

void Sys::call(const QJSValue &cb, const QJSValueList &args)
{
    if (cb.isCallable())
        QJSValue(cb).call(args);
}

QString Sys::expand(const QString &path) const
{
    QString p = path;
    if (p.startsWith(QStringLiteral("file://")))
        p = QUrl(p).toLocalFile();
    if (p == QLatin1String("~") || p.startsWith(QStringLiteral("~/")))
        p = QDir::homePath() + p.mid(1);
    return p;
}

bool Sys::has(const QString &program) const
{
    return !QStandardPaths::findExecutable(program).isEmpty();
}

void Sys::run(const QStringList &cmd, const QJSValue &cb, const QString &input, int timeoutMs)
{
    if (cmd.isEmpty() || !has(cmd.first())) {
        QTimer::singleShot(0, this, [this, cb, cmd] {
            call(cb, {-1, QString(), QStringLiteral("not installed: ") + cmd.value(0)});
        });
        return;
    }
    auto *p = new QProcess(this);
    auto *timer = new QTimer(p);
    timer->setSingleShot(true);
    connect(timer, &QTimer::timeout, p, [p] { p->kill(); });
    connect(p, &QProcess::finished, this, [this, p, cb](int code, QProcess::ExitStatus st) {
        const QString out = QString::fromUtf8(p->readAllStandardOutput());
        const QString err = QString::fromUtf8(p->readAllStandardError());
        call(cb, {st == QProcess::NormalExit ? code : -2, out, err});
        p->deleteLater();
    });
    connect(p, &QProcess::errorOccurred, this, [this, p, cb](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;
        call(cb, {-1, QString(), p->errorString()});
        p->deleteLater();
    });
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("LC_ALL"), QStringLiteral("C"));      // parse-able output
    p->setProcessEnvironment(env);
    p->start(cmd.first(), cmd.mid(1));
    if (!input.isNull()) {
        p->write(input.toUtf8());
        p->closeWriteChannel();
    }
    if (timeoutMs > 0)
        timer->start(timeoutMs);
}

void Sys::detach(const QStringList &cmd)
{
    if (!cmd.isEmpty())
        QProcess::startDetached(cmd.first(), cmd.mid(1), QDir::homePath());
}

void Sys::openUrl(const QString &url)
{
    QDesktopServices::openUrl(url.contains(QLatin1String("://")) ? QUrl(url) : QUrl::fromLocalFile(expand(url)));
}

void Sys::openTerminal(const QStringList &cmd, const QString &title)
{
    QString term = qEnvironmentVariable("TERMINAL");
    if (term.isEmpty() || !has(term))
        term = has(QStringLiteral("kitty")) ? QStringLiteral("kitty")
             : has(QStringLiteral("foot")) ? QStringLiteral("foot") : QStringLiteral("xterm");
    // keep the window open after the command, so its output can be read
    const QString script = cmd.join(QLatin1Char(' ')) + QStringLiteral("; echo; read -n1 -rsp 'done, press a key to close'");
    QStringList args;
    if (term.endsWith(QLatin1String("kitty"))) {
        if (!title.isEmpty())
            args << QStringLiteral("--title") << title;
        args << QStringLiteral("bash") << QStringLiteral("-c") << script;
    } else {
        if (!title.isEmpty() && term.endsWith(QLatin1String("foot")))
            args << QStringLiteral("--title") << title;
        args << QStringLiteral("-e") << QStringLiteral("bash") << QStringLiteral("-c") << script;
    }
    QProcess::startDetached(term, args, QDir::homePath());
}

QString Sys::read(const QString &path, int maxBytes) const
{
    QFile f(expand(path));
    if (!f.open(QIODevice::ReadOnly))
        return QString();
    return QString::fromUtf8(f.read(maxBytes));
}

bool Sys::write(const QString &path, const QString &text)
{
    const QString p = expand(path);
    QDir().mkpath(QFileInfo(p).absolutePath());
    QSaveFile f(p);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(text.toUtf8());
    return f.commit();
}

bool Sys::exists(const QString &path) const { return QFileInfo::exists(expand(path)); }
bool Sys::isDir(const QString &path) const { return QFileInfo(expand(path)).isDir(); }

QStringList Sys::list(const QString &dir, const QStringList &nameFilters, bool dirs) const
{
    QDir d(expand(dir));
    return d.entryList(nameFilters, (dirs ? QDir::Dirs : QDir::Files) | QDir::NoDotAndDotDot, QDir::Name);
}

bool Sys::removeTree(const QString &path)
{
    const QString p = QFileInfo(expand(path)).absoluteFilePath();
    if (!p.startsWith(QDir::homePath() + QLatin1Char('/')) || p.count(QLatin1Char('/')) < 4)
        return false;                       // never outside $HOME, never $HOME itself or its children
    return QDir(p).removeRecursively();
}

QVariant Sys::readJson(const QString &path) const
{
    return QJsonDocument::fromJson(read(path).toUtf8()).toVariant();
}

bool Sys::writeJson(const QString &path, const QVariant &value)
{
    const QVariant v = value.metaType() == QMetaType::fromType<QJSValue>() ? value.value<QJSValue>().toVariant() : value;
    return write(path, QString::fromUtf8(QJsonDocument::fromVariant(v).toJson(QJsonDocument::Indented)));
}

// ── D-Bus ─────────────────────────────────────────────────────────────────────────────
// A JS { "u": 5 } becomes a uint32 (D-Bus is strict about types); plain values go as they are.
static QVariant typed(const QVariant &v)
{
    if (v.metaType() == QMetaType::fromType<QVariantMap>()) {
        const QVariantMap m = v.toMap();
        if (m.size() == 1) {
            const QString t = m.firstKey();
            const QVariant x = m.first();
            if (t == QLatin1String("u")) return QVariant::fromValue<quint32>(x.toUInt());
            if (t == QLatin1String("i")) return QVariant::fromValue<qint32>(x.toInt());
            if (t == QLatin1String("t")) return QVariant::fromValue<quint64>(x.toULongLong());
            if (t == QLatin1String("x")) return QVariant::fromValue<qint64>(x.toLongLong());
            if (t == QLatin1String("d")) return QVariant::fromValue<double>(x.toDouble());
            if (t == QLatin1String("b")) return QVariant::fromValue<bool>(x.toBool());
            if (t == QLatin1String("s")) return QVariant::fromValue<QString>(x.toString());
            if (t == QLatin1String("o")) return QVariant::fromValue(QDBusObjectPath(x.toString()));
            if (t == QLatin1String("v")) return QVariant::fromValue(QDBusVariant(typed(x)));
        }
    }
    if (v.metaType() == QMetaType::fromType<double>()) {
        const double d = v.toDouble();
        if (d == qint32(d))
            return QVariant::fromValue<qint32>(qint32(d));
    }
    return v;
}

static QVariant plain(const QVariant &v);

static QVariant demarshal(const QDBusArgument &a)
{
    switch (a.currentType()) {
    case QDBusArgument::ArrayType: {
        QVariantList out;
        a.beginArray();
        while (!a.atEnd())
            out << plain(a.asVariant());
        a.endArray();
        return out;
    }
    case QDBusArgument::StructureType: {
        QVariantList out;
        a.beginStructure();
        while (!a.atEnd())
            out << plain(a.asVariant());
        a.endStructure();
        return out;
    }
    case QDBusArgument::MapType: {
        QVariantMap out;
        a.beginMap();
        while (!a.atEnd()) {
            a.beginMapEntry();
            const QVariant k = plain(a.asVariant());
            const QVariant val = plain(a.asVariant());
            a.endMapEntry();
            out.insert(k.toString(), val);
        }
        a.endMap();
        return out;
    }
    default:
        return plain(a.asVariant());
    }
}

static QVariant plain(const QVariant &v)
{
    if (v.metaType() == QMetaType::fromType<QDBusArgument>())
        return demarshal(v.value<QDBusArgument>());
    if (v.metaType() == QMetaType::fromType<QDBusVariant>())
        return plain(v.value<QDBusVariant>().variant());
    if (v.metaType() == QMetaType::fromType<QDBusObjectPath>())
        return v.value<QDBusObjectPath>().path();
    if (v.metaType() == QMetaType::fromType<QVariantList>()) {
        QVariantList out;
        for (const QVariant &x : v.toList())
            out << plain(x);
        return out;
    }
    if (v.metaType() == QMetaType::fromType<QVariantMap>()) {
        QVariantMap out;
        const QVariantMap m = v.toMap();
        for (auto it = m.begin(); it != m.end(); ++it)
            out.insert(it.key(), plain(it.value()));
        return out;
    }
    return v;
}

void Sys::dbus(const QString &bus, const QString &service, const QString &path, const QString &iface,
               const QString &method, const QVariantList &args, const QJSValue &cb)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(service, path, iface, method);
    QVariantList a;
    for (const QVariant &v : args)
        a << typed(v.metaType() == QMetaType::fromType<QJSValue>() ? v.value<QJSValue>().toVariant() : v);
    msg.setArguments(a);
    QDBusConnection conn = bus == QLatin1String("system") ? QDBusConnection::systemBus() : QDBusConnection::sessionBus();
    auto *w = new QDBusPendingCallWatcher(conn.asyncCall(msg, 15000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, cb] {
        const QDBusMessage reply = w->reply();
        if (reply.type() == QDBusMessage::ErrorMessage) {
            call(cb, {false, reply.errorMessage()});
        } else {
            QVariantList out;
            for (const QVariant &v : reply.arguments())
                out << plain(v);
            QJSEngine *eng = qjsEngine(this);
            call(cb, {true, eng ? eng->toScriptValue(out) : QJSValue()});
        }
        w->deleteLater();
    });
}

void Sys::dbusProp(const QString &bus, const QString &service, const QString &path, const QString &iface,
                   const QString &prop, const QJSValue &cb)
{
    dbus(bus, service, path, QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"),
         {iface, prop}, cb);
}

// ── storage ───────────────────────────────────────────────────────────────────────────
QVariantList Sys::drives() const
{
    QVariantList out;
    for (const QStorageInfo &s : QStorageInfo::mountedVolumes()) {
        const QString dev = QString::fromUtf8(s.device());
        const QString fs = QString::fromUtf8(s.fileSystemType());
        if (!s.isValid() || !s.isReady() || s.bytesTotal() <= 0)
            continue;
        if (!dev.startsWith(QLatin1String("/dev/")) && !fs.startsWith(QLatin1String("fuse")))
            continue;
        const QString root = s.rootPath();
        if (root.startsWith(QLatin1String("/boot")) || root.startsWith(QLatin1String("/var/lib/snapd"))
            || root.startsWith(QLatin1String("/.snapshots")))
            continue;
        out << QVariantMap{{QStringLiteral("root"), root},
                           {QStringLiteral("name"), s.name().isEmpty() ? QFileInfo(root).fileName() : s.name()},
                           {QStringLiteral("device"), dev},
                           {QStringLiteral("fs"), fs},
                           {QStringLiteral("total"), double(s.bytesTotal())},
                           {QStringLiteral("free"), double(s.bytesAvailable())},
                           {QStringLiteral("readOnly"), s.isReadOnly()},
                           {QStringLiteral("removable"), root.startsWith(QLatin1String("/run/media/")) || root.startsWith(QLatin1String("/media/"))}};
    }
    return out;
}

QVariantMap Sys::storage(const QString &path) const
{
    QStorageInfo s(expand(path));
    return {{QStringLiteral("total"), double(s.bytesTotal())},
            {QStringLiteral("free"), double(s.bytesAvailable())},
            {QStringLiteral("fs"), QString::fromUtf8(s.fileSystemType())},
            {QStringLiteral("device"), QString::fromUtf8(s.device())},
            {QStringLiteral("root"), s.rootPath()}};
}

// ── desktop entries ───────────────────────────────────────────────────────────────────
static QStringList appDirs()
{
    QStringList dirs;
    dirs << QDir::homePath() + QStringLiteral("/.local/share/applications")
         << QDir::homePath() + QStringLiteral("/.local/share/flatpak/exports/share/applications")
         << QStringLiteral("/var/lib/flatpak/exports/share/applications");
    for (const QString &d : qEnvironmentVariable("XDG_DATA_DIRS", QStringLiteral("/usr/local/share:/usr/share")).split(QLatin1Char(':')))
        if (!d.isEmpty())
            dirs << d + QStringLiteral("/applications");
    dirs.removeDuplicates();
    return dirs;
}

static QVariantMap parseDesktop(const QString &file)
{
    QFile f(file);
    QVariantMap m;
    if (!f.open(QIODevice::ReadOnly))
        return m;
    bool inEntry = false;
    const QString lang = QLocale().name().section(QLatin1Char('_'), 0, 0);
    while (!f.atEnd()) {
        const QString line = QString::fromUtf8(f.readLine()).trimmed();
        if (line.startsWith(QLatin1Char('['))) {
            inEntry = line == QLatin1String("[Desktop Entry]");
            continue;
        }
        if (!inEntry || line.startsWith(QLatin1Char('#')))
            continue;
        const int eq = line.indexOf(QLatin1Char('='));
        if (eq < 0)
            continue;
        const QString k = line.left(eq).trimmed();
        const QString v = line.mid(eq + 1).trimmed();
        if (k == QLatin1String("Name") && !m.contains(QStringLiteral("name"))) m[QStringLiteral("name")] = v;
        else if (k == QStringLiteral("Name[%1]").arg(lang)) m[QStringLiteral("name")] = v;
        else if (k == QLatin1String("Icon")) m[QStringLiteral("icon")] = v;
        else if (k == QLatin1String("Exec")) m[QStringLiteral("exec")] = v;
        else if (k == QLatin1String("Type")) m[QStringLiteral("type")] = v;
        else if (k == QLatin1String("NoDisplay")) m[QStringLiteral("noDisplay")] = v == QLatin1String("true");
        else if (k == QLatin1String("Hidden")) m[QStringLiteral("hidden")] = v == QLatin1String("true");
        else if (k == QLatin1String("X-GNOME-Autostart-enabled")) m[QStringLiteral("gnomeOff")] = v == QLatin1String("false");
        else if (k == QLatin1String("Comment") && !m.contains(QStringLiteral("comment"))) m[QStringLiteral("comment")] = v;
        else if (k == QLatin1String("MimeType")) m[QStringLiteral("mime")] = v.split(QLatin1Char(';'), Qt::SkipEmptyParts);
    }
    return m;
}

QVariantList Sys::apps(const QString &mime) const
{
    QVariantList out;
    QSet<QString> seen;
    for (const QString &dir : appDirs()) {
        for (const QString &file : QDir(dir).entryList({QStringLiteral("*.desktop")}, QDir::Files, QDir::Name)) {
            if (seen.contains(file))
                continue;
            seen.insert(file);
            QVariantMap m = parseDesktop(dir + QLatin1Char('/') + file);
            if (m.value(QStringLiteral("type")).toString() != QLatin1String("Application") || m.value(QStringLiteral("hidden")).toBool())
                continue;
            if (!mime.isEmpty() && !m.value(QStringLiteral("mime")).toStringList().contains(mime))
                continue;
            m[QStringLiteral("id")] = file;
            out << m;
        }
    }
    return out;
}

QVariantList Sys::autostart() const
{
    QVariantList out;
    QSet<QString> seen;
    const QStringList dirs = {QDir::homePath() + QStringLiteral("/.config/autostart"), QStringLiteral("/etc/xdg/autostart")};
    for (const QString &dir : dirs) {
        for (const QString &file : QDir(dir).entryList({QStringLiteral("*.desktop")}, QDir::Files, QDir::Name)) {
            if (seen.contains(file))
                continue;
            seen.insert(file);
            QVariantMap m = parseDesktop(dir + QLatin1Char('/') + file);
            m[QStringLiteral("id")] = file;
            m[QStringLiteral("on")] = !m.value(QStringLiteral("hidden")).toBool() && !m.value(QStringLiteral("gnomeOff")).toBool();
            m[QStringLiteral("user")] = dir.startsWith(QDir::homePath());
            out << m;
        }
    }
    return out;
}

bool Sys::setAutostart(const QString &id, bool on)
{
    const QString userFile = QDir::homePath() + QStringLiteral("/.config/autostart/") + id;
    QString text = read(userFile);
    if (text.isEmpty())
        text = read(QStringLiteral("/etc/xdg/autostart/") + id);
    if (text.isEmpty())
        return false;
    QStringList lines = text.split(QLatin1Char('\n'));
    lines.erase(std::remove_if(lines.begin(), lines.end(), [](const QString &l) {
        return l.startsWith(QLatin1String("Hidden=")) || l.startsWith(QLatin1String("X-GNOME-Autostart-enabled="));
    }), lines.end());
    const int at = lines.indexOf(QStringLiteral("[Desktop Entry]"));
    lines.insert(at < 0 ? lines.size() : at + 1, on ? QStringLiteral("Hidden=false") : QStringLiteral("Hidden=true"));
    return const_cast<Sys *>(this)->write(userFile, lines.join(QLatin1Char('\n')));
}

QStringList Sys::fonts(bool monospaceOnly) const
{
    QStringList out;
    for (const QString &f : QFontDatabase::families()) {
        if (QFontDatabase::isPrivateFamily(f) || f.startsWith(QLatin1String("Phosphor")))
            continue;
        if (!monospaceOnly || QFontDatabase::isFixedPitch(f))
            out << f;
    }
    return out;
}

void Sys::copy(const QString &text) { QGuiApplication::clipboard()->setText(text); }
QString Sys::hostName() const { return QSysInfo::machineHostName(); }
QString Sys::kernel() const { return QSysInfo::kernelVersion(); }

double Sys::uptime() const
{
    return read(QStringLiteral("/proc/uptime")).section(QLatin1Char(' '), 0, 0).toDouble();
}

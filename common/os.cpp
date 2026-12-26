#include "os.h"

#include <QClipboard>
#include <QCollator>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJSEngine>
#include <QJsonDocument>
#include <QPointer>
#include <QProcess>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>

QString Os::home() const { return QDir::homePath(); }

void Os::run(const QStringList &cmd, const QJSValue &cb, const QString &input, int timeoutMs)
{
    auto call = [this, cb](int code, const QString &out, const QString &err) {
        if (!cb.isCallable())
            return;
        QJSValue f = cb;
        QJSEngine *e = qjsEngine(this);
        if (!e)
            return;
        f.call({QJSValue(code), QJSValue(out), QJSValue(err)});
    };
    if (cmd.isEmpty()) {
        call(-1, {}, QStringLiteral("nothing to run"));
        return;
    }
    auto *p = new QProcess(this);
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("LC_ALL"), QStringLiteral("C.UTF-8"));
    p->setProcessEnvironment(env);
    auto *timer = new QTimer(p);
    timer->setSingleShot(true);
    connect(timer, &QTimer::timeout, p, [p] { p->kill(); });
    connect(p, &QProcess::errorOccurred, p, [p, call](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {
            call(-1, {}, p->errorString());
            p->deleteLater();
        }
    });
    connect(p, &QProcess::finished, p, [p, call](int code, QProcess::ExitStatus st) {
        call(st == QProcess::NormalExit ? code : -1, QString::fromUtf8(p->readAllStandardOutput()),
             QString::fromUtf8(p->readAllStandardError()));
        p->deleteLater();
    });
    p->start(cmd.first(), cmd.mid(1));
    if (!input.isEmpty()) {
        p->write(input.toUtf8());
    }
    p->closeWriteChannel();
    if (timeoutMs > 0)
        timer->start(timeoutMs);
}

bool Os::detach(const QStringList &cmd)
{
    return !cmd.isEmpty() && QProcess::startDetached(cmd.first(), cmd.mid(1));
}

bool Os::print(const QString &path, const QString &title, bool temporary) const
{
    QStringList args{QStringLiteral("--title"), title};
    if (temporary)
        args << QStringLiteral("--temporary");
    return QProcess::startDetached(QStringLiteral("shade-print"), args << QStringLiteral("--") << path);
}

bool Os::has(const QString &program) const
{
    return !QStandardPaths::findExecutable(program).isEmpty();
}

void Os::openUrl(const QString &url) const
{
    QDesktopServices::openUrl(url.startsWith(QLatin1Char('/')) ? QUrl::fromLocalFile(url) : QUrl(url));
}

QString Os::expand(const QString &path) const
{
    if (path.startsWith(QLatin1String("file://")))
        return QUrl(path).toLocalFile();
    if (path == QLatin1String("~"))
        return QDir::homePath();
    if (path.startsWith(QLatin1String("~/")))
        return QDir::homePath() + path.mid(1);
    return path;
}

QString Os::read(const QString &path, qint64 maxBytes) const
{
    QFile f(expand(path));
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(f.read(maxBytes));
}

bool Os::write(const QString &path, const QString &text) const
{
    const QString p = expand(path);
    QDir().mkpath(QFileInfo(p).absolutePath());
    QSaveFile f(p);
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.write(text.toUtf8());
    return f.commit();
}

QVariant Os::readJson(const QString &path) const
{
    return QJsonDocument::fromJson(read(path).toUtf8()).toVariant();
}

bool Os::writeJson(const QString &path, const QVariant &value) const
{
    QVariant v = value.metaType() == QMetaType::fromType<QJSValue>() ? value.value<QJSValue>().toVariant() : value;
    return write(path, QString::fromUtf8(QJsonDocument::fromVariant(v).toJson(QJsonDocument::Indented)));
}

bool Os::exists(const QString &path) const { return QFileInfo::exists(expand(path)); }
bool Os::isDir(const QString &path) const { return QFileInfo(expand(path)).isDir(); }
bool Os::mkpath(const QString &path) const { return QDir().mkpath(expand(path)); }

QStringList Os::list(const QString &dir, const QStringList &globs) const
{
    QDir d(expand(dir));
    QStringList names = d.entryList(globs, QDir::Files | QDir::Readable);
    QCollator c;
    c.setNumericMode(true);
    c.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(names.begin(), names.end(), [&c](const QString &a, const QString &b) { return c.compare(a, b) < 0; });
    QStringList out;
    out.reserve(names.size());
    for (const QString &n : names)
        out << d.absoluteFilePath(n);
    return out;
}

QVariantMap Os::info(const QString &path) const
{
    const QFileInfo fi(expand(path));
    if (!fi.exists())
        return {};
    return {{QStringLiteral("path"), fi.absoluteFilePath()},
            {QStringLiteral("name"), fi.fileName()},
            {QStringLiteral("base"), fi.completeBaseName()},
            {QStringLiteral("suffix"), fi.suffix().toLower()},
            {QStringLiteral("dir"), fi.absolutePath()},
            {QStringLiteral("size"), double(fi.size())},
            {QStringLiteral("modified"), fi.lastModified()},
            {QStringLiteral("isDir"), fi.isDir()}};
}

bool Os::trash(const QString &path) const
{
    return QFile::moveToTrash(expand(path));
}

void Os::copy(const QString &text) const
{
    QGuiApplication::clipboard()->setText(text);
}

QString Os::cacheDir(const QString &app) const
{
    const QString d = QDir::homePath() + QStringLiteral("/.cache/") + app;
    QDir().mkpath(d);
    return d;
}

QString Os::dataDir(const QString &app) const
{
    const QString d = QDir::homePath() + QStringLiteral("/.local/share/") + app;
    QDir().mkpath(d);
    return d;
}

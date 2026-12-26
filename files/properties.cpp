#include "fileops.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QMimeDatabase>
#include <QThread>
#include <cerrno>
#include <sys/stat.h>
#include <unistd.h>

extern "C" {
#include <mupdf/fitz.h>
}

// FileOps: the Properties dialog (details, permissions, checksums), and the pages Quick Look shows.

QVariantMap FileOps::details(const QString &path) const
{
    const QFileInfo fi(path);
    struct stat st;
    if (stat(QFile::encodeName(path).constData(), &st) != 0 && lstat(QFile::encodeName(path).constData(), &st) != 0)
        return {};
    static const QMimeDatabase db;
    const QString owner = fi.owner(), group = fi.group();
    return {{QStringLiteral("name"), fi.fileName()}, {QStringLiteral("location"), fi.absolutePath()},
            {QStringLiteral("owner"), owner.isEmpty() ? QString::number(st.st_uid) : owner},
            {QStringLiteral("group"), group.isEmpty() ? QString::number(st.st_gid) : group},
            {QStringLiteral("mode"), int(st.st_mode & 0777)}, {QStringLiteral("canChange"), st.st_uid == geteuid() || geteuid() == 0},
            {QStringLiteral("created"), fi.birthTime()}, {QStringLiteral("accessed"), fi.lastRead()}, {QStringLiteral("modified"), fi.lastModified()},
            {QStringLiteral("target"), fi.isSymLink() ? fi.readSymLink() : QString()},
            {QStringLiteral("mime"), fi.isDir() ? QStringLiteral("inode/directory") : db.mimeTypeForFile(fi).name()}};
}

void FileOps::setMode(const QStringList &paths, int mode, bool inside)
{
    QList<Step> steps;
    int failed = 0;
    auto set = [&](const QString &p, mode_t to) {
        const QByteArray n = QFile::encodeName(p);
        struct stat st;
        if (stat(n.constData(), &st) != 0) {
            ++failed;
            return;
        }
        to |= st.st_mode & 07000;                 // setuid, sticky: as they are
        if (to == (st.st_mode & 07777))
            return;
        if (chmod(n.constData(), to) == 0)
            steps.append({Step::Mode, p, QString::number(st.st_mode & 07777, 8)});
        else
            ++failed;
    };
    for (const QString &p : paths) {
        const QFileInfo top(p);
        if (inside && top.isDir() && !top.isSymLink()) {
            QStringList all;
            QDirIterator it(p, QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System, QDirIterator::Subdirectories);
            while (it.hasNext())
                all.append(it.next());
            // the innermost first: taking away the right to enter a folder must not lock out the rest
            for (int i = int(all.size()) - 1; i >= 0; --i) {
                const QFileInfo fi(all[i]);
                if (fi.isSymLink())
                    continue;
                struct stat st;
                if (stat(QFile::encodeName(all[i]).constData(), &st) != 0) {
                    ++failed;
                    continue;
                }
                const mode_t rw = mode & 0666;
                set(all[i], fi.isDir() ? rw | ((rw & 0444) >> 2) : rw | (st.st_mode & 0111));
            }
        }
        set(p, mode & 0777);
    }
    record(tr("Change Permissions"), steps);
    if (failed)
        emit error(tr("Could not change the permissions of %n item(s)", nullptr, failed).replace(QStringLiteral("(s)"), failed == 1 ? QString() : QStringLiteral("s")));
}

void FileOps::checksum(const QString &path, const QString &algorithm)
{
    static const QHash<QString, QCryptographicHash::Algorithm> kinds = {
        {QStringLiteral("md5"), QCryptographicHash::Md5}, {QStringLiteral("sha1"), QCryptographicHash::Sha1},
        {QStringLiteral("sha256"), QCryptographicHash::Sha256}, {QStringLiteral("sha512"), QCryptographicHash::Sha512}};
    if (!kinds.contains(algorithm))
        return;
    QThread *t = QThread::create([this, path, algorithm] {
        QFile f(path);
        QString hex;
        if (f.open(QIODevice::ReadOnly)) {
            QCryptographicHash h(kinds[algorithm]);
            bool ok = true;
            while (ok && !f.atEnd() && !m_closing.load()) {
                const QByteArray part = f.read(1 << 20);
                ok = !part.isEmpty();
                h.addData(part);
            }
            if (ok && f.error() == QFileDevice::NoError)
                hex = QString::fromLatin1(h.result().toHex());
        }
        QMetaObject::invokeMethod(this, [this, path, algorithm, hex] { emit checksumReady(path, algorithm, hex); }, Qt::QueuedConnection);
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    m_threads.removeAll(nullptr);
    m_threads.append(t);
    t->start(QThread::LowPriority);
}

int FileOps::pages(const QString &path) const
{
    fz_context *ctx = fz_new_context(nullptr, nullptr, 16 << 20);
    if (!ctx)
        return 0;
    fz_document *doc = nullptr;
    int n = 0;
    fz_var(doc);
    fz_var(n);
    const QByteArray p = QFile::encodeName(path);
    fz_try(ctx)
    {
        fz_register_document_handlers(ctx);
        doc = fz_open_document(ctx, p.constData());
        n = fz_needs_password(ctx, doc) ? 0 : fz_count_pages(ctx, doc);
    }
    fz_always(ctx) fz_drop_document(ctx, doc);
    fz_catch(ctx) n = 0;
    fz_drop_context(ctx);
    return n;
}

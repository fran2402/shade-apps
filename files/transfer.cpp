#include "transfer.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QSet>
#include <QStorageInfo>
#include <cerrno>
#include <cstdio>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static QString say(const char *text) { return QCoreApplication::translate("Transfer", text); }
static QString nameOf(const QString &path) { return QFileInfo(path).fileName(); }

static QString sizeText(qint64 b)
{
    static const char *units[] = {"B", "KB", "MB", "GB", "TB"};
    double v = b;
    int i = 0;
    for (; v >= 1024 && i < 4; ++i)
        v /= 1024;
    return QString::number(v, 'f', i && v < 10 ? 1 : 0) + QLatin1Char(' ') + QLatin1String(units[i]);
}

// --------------------------------------------------------------------------- small things

bool Files::exists(const QString &path)
{
    struct stat st;
    return lstat(QFile::encodeName(path).constData(), &st) == 0;
}

QString Files::freeName(const QString &dir, const QString &name)
{
    const QString base = dir.endsWith(QLatin1Char('/')) ? dir : dir + QLatin1Char('/');
    if (!exists(base + name))
        return base + name;
    // "report.pdf" → "report (2).pdf"; folders and dotfiles keep the whole name in front
    const int dot = name.lastIndexOf(QLatin1Char('.'));
    const bool split = dot > 0 && !QFileInfo(base + name).isDir();
    const QString stem = split ? name.left(dot) : name, ext = split ? name.mid(dot) : QString();
    for (int n = 2;; ++n) {
        const QString p = base + stem + QStringLiteral(" (%1)").arg(n) + ext;
        if (!exists(p))
            return p;
    }
}

bool Files::remove(const QString &path)
{
    const QFileInfo fi(path);
    return fi.isDir() && !fi.isSymLink() ? QDir(path).removeRecursively() : QFile::remove(path);
}

bool Files::renameTo(const QString &from, const QString &to)
{
    const QByteArray a = QFile::encodeName(from), b = QFile::encodeName(to);
    if (renameat2(AT_FDCWD, a.constData(), AT_FDCWD, b.constData(), RENAME_NOREPLACE) == 0)
        return true;
    // some file systems (sshfs, older NFS) don't have the flag
    if ((errno == EINVAL || errno == ENOSYS || errno == ENOTSUP) && !exists(to))
        return ::rename(a.constData(), b.constData()) == 0;
    return false;
}

QString Files::trashInfo(const QString &trashed)
{
    const QFileInfo fi(trashed);
    return QFileInfo(fi.absolutePath()).absolutePath() + QStringLiteral("/info/") + fi.fileName() + QStringLiteral(".trashinfo");
}

bool Files::toTrash(const QString &path, QString *where)
{
    QString at;
    if (!QFile::moveToTrash(path, &at))
        return false;
    if (where)
        *where = at;
    return true;
}

// --------------------------------------------------------------------------- copying

void Transfer::measure(const QString &path, int &files, qint64 &bytes) const
{
    const QFileInfo fi(path);
    if (fi.isDir() && !fi.isSymLink()) {
        const QFileInfoList kids = QDir(path).entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
        for (const QFileInfo &k : kids) {
            if (cancelled())
                return;
            measure(k.absoluteFilePath(), files, bytes);
        }
        return;
    }
    ++files;
    if (!fi.isSymLink())
        bytes += fi.size();
}

bool Transfer::copyFile(const QString &from, const QString &to, bool sync, QString &problem)
{
    QFile in(from), out(to);
    if (!in.open(QIODevice::ReadOnly)) {
        problem = say("Could not read %1: %2").arg(nameOf(from), in.errorString());
        return false;
    }
    if (!out.open(QIODevice::WriteOnly | QIODevice::NewOnly)) {
        problem = say("Could not write %1: %2").arg(nameOf(to), out.errorString());
        return false;
    }
    QByteArray buf(1 << 20, Qt::Uninitialized);
    bool ok = true;
    for (;;) {
        if (cancelled()) {
            ok = false;
            break;
        }
        const qint64 n = in.read(buf.data(), buf.size());
        if (n < 0) {
            problem = say("Could not read %1: %2").arg(nameOf(from), in.errorString());
            ok = false;
            break;
        }
        if (n == 0)
            break;
        if (out.write(buf.constData(), n) != n) {
            problem = say("Could not write %1: %2").arg(nameOf(to), out.errorString());
            ok = false;
            break;
        }
        m_bytes += n;
        onProgress(m_files, m_bytes);
    }
    // the last part of a file (all of a small one) is only written now: a full disk shows here
    if (ok && (!out.flush() || (sync && fdatasync(out.handle()) != 0 && errno != EINVAL && errno != ENOTSUP))) {
        problem = say("Could not write %1: %2").arg(nameOf(to), out.error() ? out.errorString() : QString::fromLocal8Bit(strerror(errno)));
        ok = false;
    }
    if (ok) {
        out.setPermissions(in.permissions());
        out.setFileTime(QFileInfo(from).lastModified(), QFileDevice::FileModificationTime);
    }
    out.close();
    if (ok && out.error() != QFileDevice::NoError) {
        problem = say("Could not write %1: %2").arg(nameOf(to), out.errorString());
        ok = false;
    }
    if (!ok)
        QFile::remove(to);                         // no half files
    return ok;
}

// everything at from, as to (which isn't there yet). Goes on after a file that fails
bool Transfer::copyTree(const QString &from, const QString &to, bool sync, QString &problem)
{
    if (cancelled())
        return false;
    const QFileInfo fi(from);
    if (fi.isSymLink()) {
        ++m_files;
        if (QFile::link(fi.readSymLink(), to))
            return true;
        problem = say("Could not create the link %1").arg(nameOf(to));
        return false;
    }
    if (fi.isDir()) {
        if (!fi.isReadable()) {
            problem = say("Could not read %1: permission denied").arg(fi.fileName());
            return false;
        }
        if (!QDir().mkpath(to)) {
            problem = say("Could not create the folder %1").arg(nameOf(to));
            return false;
        }
        bool ok = true;
        const QFileInfoList kids = QDir(from).entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
        for (const QFileInfo &k : kids)
            ok &= copyTree(k.absoluteFilePath(), to + QLatin1Char('/') + k.fileName(), sync, problem);
        QFile::setPermissions(to, fi.permissions());      // (last: it may be read-only)
        return ok;
    }
    if (!fi.isFile()) {                            // a socket, a pipe: reading one would never end
        ++m_files;
        problem = say("%1 is not a regular file").arg(fi.fileName());
        return false;
    }
    const bool ok = copyFile(from, to, sync, problem);
    ++m_files;
    onProgress(m_files, m_bytes);
    return ok;
}

// --------------------------------------------------------------------------- one item into place

bool Transfer::place(const Unit &u, bool move, TransferResult &r)
{
    const bool there = Files::exists(u.to);
    if (there && !u.replace) {
        r.problem = say("%1 already exists").arg(nameOf(u.to));
        return false;
    }
    // what is replaced goes to the trash, and comes back if the new one can't take its place
    QString trashed;
    auto clear = [&] {
        if (!there)
            return true;
        if (Files::toTrash(u.to, &trashed))
            return true;
        r.problem = say("Could not move the existing %1 to the Trash. It was not replaced.").arg(nameOf(u.to));
        return false;
    };
    auto unclear = [&] {
        if (!trashed.isEmpty() && Files::renameTo(trashed, u.to))
            QFile::remove(Files::trashInfo(trashed));
    };
    auto did = [&](Step s) {
        if (!trashed.isEmpty())
            r.steps.append({Step::Vanished, u.to, trashed});
        r.steps.append(s);
    };

    if (move) {
        struct stat a, b;
        const bool near = lstat(QFile::encodeName(u.from).constData(), &a) == 0
            && stat(QFile::encodeName(QFileInfo(u.to).absolutePath()).constData(), &b) == 0 && a.st_dev == b.st_dev;
        if (near) {
            if (!clear())
                return false;
            if (Files::renameTo(u.from, u.to)) {
                did({Step::Moved, u.from, u.to});
                return true;
            }
            const int why = errno;
            unclear();
            trashed.clear();
            if (why != EXDEV) {
                r.problem = say("Could not move %1: %2").arg(nameOf(u.from), QString::fromLocal8Bit(strerror(why)));
                return false;
            }
        }
    }

    // beside its place first, so that a copy that fails replaces nothing
    const QString part = there ? Files::freeName(QFileInfo(u.to).absolutePath(), QStringLiteral(".") + nameOf(u.to) + QStringLiteral(".shade-part")) : u.to;
    QString problem;
    const bool whole = copyTree(u.from, part, move, problem);
    if (!whole) {
        r.problem = problem;
        // a move leaves the original alone, so the part copy goes; a copy keeps what it could read
        if (move || there || cancelled() || !QFileInfo(u.from).isDir()) {
            if (Files::exists(part))
                Files::remove(part);
            return false;
        }
        did({Step::Appeared, {}, u.to});
        return false;
    }
    if (there) {
        if (!clear()) {
            Files::remove(part);
            return false;
        }
        if (!Files::renameTo(part, u.to)) {
            r.problem = say("Could not replace %1").arg(nameOf(u.to));
            unclear();
            trashed.clear();
            Files::remove(part);
            return false;
        }
    }
    if (!move) {
        did({Step::Appeared, {}, u.to});
        return true;
    }
    if (!Files::remove(u.from)) {
        r.problem = say("%1 was copied, but the original could not be deleted").arg(nameOf(u.from));
        did({Step::Appeared, {}, u.to});
        return false;
    }
    did({Step::Moved, u.from, u.to});
    return true;
}

// a folder into one of the same name: its files one by one, folders that are in both the same way
void Transfer::expand(const QString &from, const QString &to, QList<Unit> &units, QStringList &emptied)
{
    const QFileInfoList kids = QDir(from).entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
    for (const QFileInfo &k : kids) {
        const QString t = to + QLatin1Char('/') + k.fileName();
        const QFileInfo there(t);
        if (k.isDir() && !k.isSymLink() && there.isDir() && !there.isSymLink())
            expand(k.absoluteFilePath(), t, units, emptied);
        else
            units.append({k.absoluteFilePath(), t, true});
    }
    emptied.append(from);                          // the inner ones come first
}

TransferResult Transfer::run(const QStringList &sources, const QString &destination, bool move, const QHash<QString, QString> &policy)
{
    TransferResult r;
    m_files = 0;
    m_bytes = 0;
    const QString dest = QDir::cleanPath(destination);
    const QString inDest = dest == QLatin1String("/") ? dest : dest + QLatin1Char('/');
    QList<Unit> units;
    QStringList emptied;
    QSet<QString> taken;                           // names this very job is going to use
    for (const QString &s : sources) {
        const QString src = QDir::cleanPath(s);
        const QFileInfo fi(src);
        if (!Files::exists(src)) {
            r.problem = say("%1 no longer exists").arg(fi.fileName());
            continue;
        }
        if (fi.isDir() && !fi.isSymLink() && inDest.startsWith(src + QLatin1Char('/'))) {
            r.problem = say("A folder cannot be placed inside itself: %1").arg(fi.fileName());
            continue;
        }
        QString to = inDest + fi.fileName();
        const bool there = Files::exists(to);
        QString how = there && to != src ? policy.value(s, QStringLiteral("keep")) : QStringLiteral("keep");
        if (to == src && move)
            continue;
        if (how == QLatin1String("skip"))
            continue;
        const QFileInfo at(to);
        if (how == QLatin1String("merge") && (!fi.isDir() || fi.isSymLink() || !at.isDir() || at.isSymLink()))
            how = QStringLiteral("replace");
        if (how == QLatin1String("replace") && src.startsWith(to + QLatin1Char('/'))) {
            r.problem = say("%1 contains the item that would replace it").arg(at.fileName());
            continue;
        }
        if (how == QLatin1String("merge")) {
            expand(src, to, units, emptied);
            r.created.append(to);
            continue;
        }
        if (how == QLatin1String("keep")) {
            to = Files::freeName(dest, fi.fileName());
            for (int n = 2; taken.contains(to); ++n)          // two sources of one name (a search's results)
                to = Files::freeName(dest, fi.isDir() || fi.completeBaseName().isEmpty() || fi.suffix().isEmpty()
                                               ? fi.fileName() + QStringLiteral(" (%1)").arg(n)
                                               : fi.completeBaseName() + QStringLiteral(" (%1).").arg(n) + fi.suffix());
        }
        taken.insert(to);
        units.append({src, to, how == QLatin1String("replace")});
        r.created.append(to);
    }

    // how much there is to write: all of a copy, and what a move takes to another drive
    struct stat d;
    const bool known = stat(QFile::encodeName(dest).constData(), &d) == 0;
    int files = 0;
    qint64 bytes = 0;
    for (const Unit &u : std::as_const(units)) {
        struct stat s;
        if (!move || !known || lstat(QFile::encodeName(u.from).constData(), &s) != 0 || s.st_dev != d.st_dev)
            measure(u.from, files, bytes);
    }
    onPlanned(files, bytes);
    if (checkRoom && bytes > 0) {
        const QStorageInfo room(dest);
        if (room.isValid() && room.bytesTotal() > 0 && bytes > room.bytesAvailable()) {
            r.problem = say("Not enough space: %1 needed, %2 available").arg(sizeText(bytes), sizeText(room.bytesAvailable()));
            r.created.clear();
            return r;
        }
    }

    for (const Unit &u : std::as_const(units)) {
        if (cancelled())
            break;
        place(u, move, r);
    }
    if (move)
        for (const QString &e : std::as_const(emptied))
            QDir().rmdir(e);                       // only goes if everything in it went
    QStringList real;
    for (const QString &c : std::as_const(r.created))
        if (Files::exists(c))
            real.append(c);
    r.created = real;
    onProgress(m_files, m_bytes);
    return r;
}

// --------------------------------------------------------------------------- many names at once

TransferResult Transfer::rename(const QStringList &from, const QStringList &to)
{
    TransferResult r;
    if (from.size() != to.size())
        return r;
    // each target must be free, or be one of the names that go
    const QSet<QString> going(from.begin(), from.end());
    QSet<QString> want;
    for (int i = 0; i < from.size(); ++i) {
        if (want.contains(to[i]) || (Files::exists(to[i]) && !going.contains(to[i]))) {
            r.problem = say("%1 already exists").arg(nameOf(to[i]));
            return r;
        }
        want.insert(to[i]);
    }
    // through names of their own, so a and b can swap
    QStringList via;
    bool ok = true;
    for (int i = 0; ok && i < from.size(); ++i) {
        if (from[i] == to[i]) {
            via.append(from[i]);
            continue;
        }
        const QString t = Files::freeName(QFileInfo(from[i]).absolutePath(), QStringLiteral(".shade-rename-%1").arg(i));
        ok = Files::renameTo(from[i], t);
        if (ok)
            via.append(t);
        else
            r.problem = say("Could not rename %1").arg(nameOf(from[i]));
    }
    int done = 0;
    for (; ok && done < via.size(); ++done) {
        ok = via[done] == to[done] || Files::renameTo(via[done], to[done]);
        if (!ok) {
            r.problem = say("Could not rename %1").arg(nameOf(from[done]));
            break;
        }
    }
    if (!ok) {                                     // all or none
        for (int i = done - 1; i >= 0; --i)
            if (via[i] != to[i])
                Files::renameTo(to[i], via[i]);
        for (int i = 0; i < via.size(); ++i)
            if (via[i] != from[i])
                Files::renameTo(via[i], from[i]);
        return r;
    }
    for (int i = 0; i < from.size(); ++i) {
        if (from[i] != to[i])
            r.steps.append({Step::Moved, from[i], to[i]});
        r.created.append(to[i]);
    }
    return r;
}

// --------------------------------------------------------------------------- back again

TransferResult Transfer::reverse(const QList<Step> &steps)
{
    TransferResult r;
    m_files = 0;
    m_bytes = 0;
    onPlanned(int(steps.size()), 0);
    // a rename of several can hold a → b and b → a: those go back together
    QStringList from, to;
    bool swaps = steps.size() > 1;
    for (const Step &s : steps) {
        swaps &= s.kind == Step::Moved && QFileInfo(s.from).absolutePath() == QFileInfo(s.to).absolutePath();
        from.append(s.to);
        to.append(s.from);
    }
    if (swaps)
        return rename(from, to);

    for (int i = int(steps.size()) - 1; i >= 0 && !cancelled(); --i) {
        const Step &s = steps[i];
        switch (s.kind) {
        case Step::Moved:
            if (!Files::exists(s.to)) {
                r.problem = say("%1 is no longer where it was moved to").arg(nameOf(s.to));
            } else {
                QDir().mkpath(QFileInfo(s.from).absolutePath());
                if (place({s.to, s.from, false}, true, r))
                    r.created.append(s.from);
            }
            break;
        case Step::Appeared: {
            QString at;
            if (!Files::exists(s.to))
                break;                             // gone already
            if (Files::toTrash(s.to, &at))
                r.steps.append({Step::Vanished, s.to, at});
            else
                r.problem = say("Could not move %1 to the Trash").arg(nameOf(s.to));
            break;
        }
        case Step::Vanished:
            if (!Files::exists(s.to)) {
                r.problem = say("%1 is no longer in the Trash").arg(nameOf(s.from));
                break;
            }
            QDir().mkpath(QFileInfo(s.from).absolutePath());
            if (Files::renameTo(s.to, s.from)) {
                QFile::remove(Files::trashInfo(s.to));
                r.steps.append({Step::Appeared, {}, s.from});
                r.created.append(s.from);
            } else {
                r.problem = Files::exists(s.from) ? say("%1 already exists").arg(nameOf(s.from)) : say("Could not restore %1").arg(nameOf(s.from));
            }
            break;
        case Step::Mode: {
            struct stat st;
            const QByteArray p = QFile::encodeName(s.from);
            if (stat(p.constData(), &st) != 0 || chmod(p.constData(), s.to.toUInt(nullptr, 8)) != 0)
                r.problem = say("Could not change the permissions of %1").arg(nameOf(s.from));
            else
                r.steps.append({Step::Mode, s.from, QString::number(st.st_mode & 07777, 8)});
            break;
        }
        }
        onProgress(int(steps.size()) - i, 0);
    }
    return r;
}

#include "fileops.h"
#include "foldermodel.h"
#include "volumes.h"

#include <QClipboard>
#include <memory>
#include <map>
#include <functional>
#include <QCryptographicHash>
#include <QStringDecoder>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDesktopServices>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QMimeData>
#include <QMimeDatabase>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QThread>
#include <QUrl>
#include <QXmlStreamReader>
#include <sys/stat.h>
#include <unistd.h>

extern "C" {
#include <mupdf/fitz.h>
}

static QString freeNameIn(const QString &dir, const QString &name) { return Files::freeName(dir, name); }
static bool removeAny(const QString &path) { return Files::remove(path); }

FileOps::FileOps(QObject *parent) : QObject(parent)
{
    loadTags();
    QDir().mkpath(trashPath());
    m_trashWatch.addPath(trashPath());
    connect(&m_trashWatch, &QFileSystemWatcher::directoryChanged, this, &FileOps::countTrash);
    countTrash();

    connect(QGuiApplication::clipboard(), &QClipboard::dataChanged, this, &FileOps::clipboardChanged);

    refreshDrives();
    m_drivePoll.setInterval(15000);              // drives come and go; free space changes
    connect(&m_drivePoll, &QTimer::timeout, this, [this] { refreshDrives(); refreshPhones(); });
}

void FileOps::wake()
{
    m_settings.sync();
    loadTags();
    emit placesChanged();
    emit tagsChanged();
    refreshDrives();
    refreshPhones();
    if (!m_drivePoll.isActive())                 // a stick plugged in or pulled out shows at once
        for (const char *change : {"InterfacesAdded", "InterfacesRemoved"})
            QDBusConnection::systemBus().connect(QStringLiteral("org.freedesktop.UDisks2"), QStringLiteral("/org/freedesktop/UDisks2"),
                                                 QStringLiteral("org.freedesktop.DBus.ObjectManager"), QLatin1String(change), this, SLOT(refreshDrives()));
    m_drivePoll.start();
}

FileOps::~FileOps()
{
    m_cancel = m_closing = true;
    for (const QPointer<QThread> &t : std::as_const(m_threads))
        if (t)
            t->wait();
}

// --------------------------------------------------------------------------- places, drives

static QString pinIconKey(const QString &dir)
{
    return QStringLiteral("files/pinIcon/") + QString::fromLatin1(dir.toUtf8().toHex());
}

QVariantList FileOps::places() const
{
    QVariantList out;
    auto add = [&](const QString &name, const QString &path, const char *icon, bool pinned) {
        if (!path.isEmpty() && QFileInfo(path).isDir())
            out.append(QVariantMap{{QStringLiteral("name"), name}, {QStringLiteral("path"), path},
                                   {QStringLiteral("icon"), QString::fromLatin1(icon)}, {QStringLiteral("pinned"), pinned}});
    };
    const QString home = QDir::homePath();
    auto std = [&](QStandardPaths::StandardLocation l) {
        const QString p = QStandardPaths::writableLocation(l);
        return p == home ? QString() : p;           // unset XDG dirs fall back to home
    };
    add(QStringLiteral("Home"), home, "house", false);
    add(QStringLiteral("Desktop"), std(QStandardPaths::DesktopLocation), "desktop", false);
    add(QStringLiteral("Documents"), std(QStandardPaths::DocumentsLocation), "file-text", false);
    add(QStringLiteral("Downloads"), std(QStandardPaths::DownloadLocation), "download-simple", false);
    add(QStringLiteral("Pictures"), std(QStandardPaths::PicturesLocation), "image", false);
    add(QStringLiteral("Videos"), std(QStandardPaths::MoviesLocation), "film-strip", false);
    add(QStringLiteral("Music"), std(QStandardPaths::MusicLocation), "music-notes", false);
    add(QStringLiteral("Projects"), home + QStringLiteral("/Projects"), "code", false);
    for (const QString &p : m_settings.value(QStringLiteral("files/pinned")).toStringList()) {
        const QString icon = m_settings.value(pinIconKey(p), QStringLiteral("push-pin")).toString();
        add(QFileInfo(p).fileName(), p, icon.toLatin1().constData(), true);
    }
    return out;
}

void FileOps::pin(const QString &dir)
{
    QStringList l = m_settings.value(QStringLiteral("files/pinned")).toStringList();
    if (l.contains(dir))
        return;
    l.append(dir);
    m_settings.setValue(QStringLiteral("files/pinned"), l);
    emit placesChanged();
}

void FileOps::unpin(const QString &dir)
{
    QStringList l = m_settings.value(QStringLiteral("files/pinned")).toStringList();
    if (l.removeAll(dir)) {
        m_settings.setValue(QStringLiteral("files/pinned"), l);
        m_settings.remove(pinIconKey(dir));
        emit placesChanged();
    }
}

void FileOps::setPinIcon(const QString &dir, const QString &icon)
{
    m_settings.setValue(pinIconKey(dir), icon);
    emit placesChanged();
}

bool FileOps::isPinned(const QString &dir) const
{
    return m_settings.value(QStringLiteral("files/pinned")).toStringList().contains(dir);
}

static QString shortDevice(const QString &device)
{
    static const QRegularExpression disk(QStringLiteral("^/dev/(nvme\\d+|sd[a-z]+|vd[a-z]+|mmcblk\\d+)"));
    const auto m = disk.match(device);
    return m.hasMatch() ? m.captured(1) : QFileInfo(device).fileName();
}

static QVariantList scanDrives()
{
    QVariantList out;
    QHash<QString, int> byDevice;
    for (const QStorageInfo &v : QStorageInfo::mountedVolumes()) {
        const QString dev = QString::fromUtf8(v.device());
        const QString root = v.rootPath();
        if (!v.isValid() || !v.isReady() || !dev.startsWith(QLatin1String("/dev/"))
            || root.startsWith(QLatin1String("/boot")) || root.startsWith(QLatin1String("/efi"))
            || root.startsWith(QLatin1String("/var")) || root.startsWith(QLatin1String("/snap")))
            continue;
        const QString name = root == QLatin1String("/") ? shortDevice(dev) + QStringLiteral(" · system")
                           : !v.name().isEmpty() ? v.name() : QFileInfo(root).fileName();
        const QVariantMap m{{QStringLiteral("name"), name}, {QStringLiteral("path"), root},
                            {QStringLiteral("free"), v.bytesAvailable()}, {QStringLiteral("total"), v.bytesTotal()},
                            {QStringLiteral("device"), shortDevice(dev)}, {QStringLiteral("object"), QString()},
                            {QStringLiteral("encrypted"), false}, {QStringLiteral("removable"), false}, {QStringLiteral("system"), true}};
        // one entry per device (btrfs subvolumes mount it several times): the shortest path
        if (auto it = byDevice.find(dev); it != byDevice.end()) {
            if (root.size() < out[*it].toMap().value(QStringLiteral("path")).toString().size())
                out[*it] = m;
            continue;
        }
        byDevice.insert(dev, out.size());
        out.append(m);
    }
    // what UDisks knows of them (which can be ejected), and the ones that aren't mounted
    const QVariantList known = Volumes::scan();
    for (const QVariant &v : known) {
        const QVariantMap k = v.toMap();
        const QString path = k.value(QStringLiteral("path")).toString();
        if (path.isEmpty()) {
            out.append(k);
            continue;
        }
        for (QVariant &o : out) {
            QVariantMap m = o.toMap();
            if (m.value(QStringLiteral("path")).toString() != path)
                continue;
            for (const char *key : {"object", "removable", "system"})
                m[QLatin1String(key)] = k.value(QLatin1String(key));
            o = m;
        }
    }
    return out;
}

// mountinfo writes spaces and the like as \040
static QString unescapeMount(const QByteArray &f)
{
    QByteArray o;
    for (int i = 0; i < f.size(); ++i) {
        if (f[i] == '\\' && i + 3 < f.size()) {
            bool ok = false;
            const int c = f.mid(i + 1, 3).toInt(&ok, 8);
            if (ok) { o += char(c); i += 3; continue; }
        }
        o += f[i];
    }
    return QString::fromUtf8(o);
}

// Folders that another machine or a cloud fills: rclone (Nextcloud …), sshfs, NFS, SMB, WebDAV,
// and what GVfs mounts (shares, MTP phones). Not KDE Connect's phone mounts: the phones list has those.
static QVariantList scanLinked()
{
    QVariantList out;
    auto add = [&](const QString &path, const QString &name, const QString &fs, const QString &detail) {
        const bool cloud = fs.contains(QLatin1String("rclone")) || fs.contains(QLatin1String("dav"))
                        || fs.contains(QLatin1String("s3")) || fs.contains(QLatin1String("google"));
        const QStorageInfo v(path);
        out.append(QVariantMap{{QStringLiteral("name"), name}, {QStringLiteral("path"), path},
                               {QStringLiteral("icon"), cloud ? QStringLiteral("cloud") : QStringLiteral("link-simple")},
                               {QStringLiteral("detail"), detail},
                               {QStringLiteral("free"), v.isValid() ? v.bytesAvailable() : -1},
                               {QStringLiteral("total"), v.isValid() ? v.bytesTotal() : -1}});
    };
    QFile f(QStringLiteral("/proc/self/mountinfo"));
    if (!f.open(QIODevice::ReadOnly))
        return out;
    QString gvfs;
    for (const QByteArray &line : f.readAll().split('\n')) {
        const int dash = line.indexOf(" - ");
        if (dash < 0)
            continue;
        const QList<QByteArray> a = line.left(dash).split(' '), b = line.mid(dash + 3).split(' ');
        if (a.size() < 5 || b.size() < 2)
            continue;
        const QString path = unescapeMount(a[4]), fs = QString::fromUtf8(b[0]), source = unescapeMount(b[1]);
        if (fs == QLatin1String("fuse.gvfsd-fuse")) {
            gvfs = path;
            continue;
        }
        const bool remote = (fs.startsWith(QLatin1String("fuse.")) && fs != QLatin1String("fuse.portal")
                             && fs != QLatin1String("fuse.xdg-document-portal") && !fs.contains(QLatin1String("kio")))
                         || fs.startsWith(QLatin1String("nfs")) || fs == QLatin1String("cifs")
                         || fs == QLatin1String("smb3") || fs == QLatin1String("davfs");
        if (!remote || path.startsWith(QLatin1String("/run/")) || path.startsWith(QLatin1String("/proc"))
            || path.startsWith(QLatin1String("/sys")))
            continue;
        // where it comes from: the host of user@host:/path, else the remote's name
        QString detail = source;
        if (const int at = detail.indexOf(QLatin1Char('@')); at >= 0)
            detail = detail.mid(at + 1);
        detail = detail.section(QLatin1Char(':'), 0, 0);
        if (fs.contains(QLatin1String("rclone")))
            detail = QStringLiteral("rclone");
        add(path, QFileInfo(path).fileName(), fs, detail);
    }
    if (!gvfs.isEmpty()) {
        // "smb-share:server=nas,share=media" → "media"; "mtp:host=Google_Pixel_7" → "Google Pixel 7"
        for (const QFileInfo &fi : QDir(gvfs).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot)) {
            QString name = fi.fileName().section(QLatin1Char('='), -1).replace(QLatin1Char('_'), QLatin1Char(' '));
            add(fi.absoluteFilePath(), name, fi.fileName().section(QLatin1Char(':'), 0, 0), fi.fileName().section(QLatin1Char(':'), 0, 0));
        }
    }
    return out;
}

void FileOps::refreshDrives()
{
    if (m_drivesBusy)
        return;
    m_drivesBusy = true;
    QThread *t = QThread::create([this] {
        const QVariantList drives = scanDrives(), linked = scanLinked();
        QMetaObject::invokeMethod(this, [this, drives, linked] {
            m_drivesBusy = false;
            if (drives != m_drives || linked != m_linked) {
                m_drives = drives;
                m_linked = linked;
                emit drivesChanged();
            }
        }, Qt::QueuedConnection);
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    m_threads.removeAll(nullptr);
    m_threads.append(t);
    t->start(QThread::LowPriority);
}

QVariantList FileOps::roots() const
{
    QVariantList out;
    for (const QVariant &v : m_drives) {
        const QVariantMap m = v.toMap();
        const QString path = m.value(QStringLiteral("path")).toString();
        if (!path.isEmpty() && path != QLatin1String("/"))
            out.append(QVariantMap{{QStringLiteral("path"), m.value(QStringLiteral("path"))}, {QStringLiteral("name"), m.value(QStringLiteral("name"))},
                                   {QStringLiteral("icon"), QStringLiteral("hard-drives")}, {QStringLiteral("remote"), false}});
    }
    for (const QVariant &v : m_linked) {
        const QVariantMap m = v.toMap();
        out.append(QVariantMap{{QStringLiteral("path"), m.value(QStringLiteral("path"))}, {QStringLiteral("name"), m.value(QStringLiteral("name"))},
                               {QStringLiteral("icon"), m.value(QStringLiteral("icon"))}, {QStringLiteral("remote"), true}});
    }
    for (const QVariant &v : m_phones) {
        const QVariantMap phone = v.toMap();
        const QVariantList dirs = m_phoneDirs.value(phone.value(QStringLiteral("id")).toString());
        for (const QVariant &d : dirs) {
            const QVariantMap dir = d.toMap();
            out.append(QVariantMap{{QStringLiteral("path"), dir.value(QStringLiteral("path"))},
                                   {QStringLiteral("name"), phone.value(QStringLiteral("name")).toString()
                                        + (dirs.size() > 1 ? QStringLiteral(" · ") + dir.value(QStringLiteral("name")).toString() : QString())},
                                   {QStringLiteral("icon"), QStringLiteral("device-mobile")}, {QStringLiteral("remote"), true}});
        }
    }
    return out;
}

QVariantMap FileOps::volume(const QString &path) const
{
    const QStorageInfo v(path);
    return {{QStringLiteral("free"), v.bytesAvailable()}, {QStringLiteral("total"), v.bytesTotal()},
            {QStringLiteral("device"), shortDevice(QString::fromUtf8(v.device()))}};
}

// --------------------------------------------------------------------------- phones

void FileOps::refreshPhones()
{
    auto *all = new QProcess(this);
    connect(all, &QProcess::finished, this, [this, all] {
        all->deleteLater();
        QVariantList phones;
        for (const QString &l : QString::fromUtf8(all->readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
            const int sp = l.indexOf(QLatin1Char(' '));
            if (sp > 0)
                phones.append(QVariantMap{{QStringLiteral("id"), l.left(sp)}, {QStringLiteral("name"), l.mid(sp + 1).trimmed()},
                                          {QStringLiteral("reachable"), false}});
        }
        auto *avail = new QProcess(this);
        connect(avail, &QProcess::finished, this, [this, avail, phones]() mutable {
            avail->deleteLater();
            const QString out = QString::fromUtf8(avail->readAllStandardOutput());
            for (QVariant &v : phones) {
                QVariantMap m = v.toMap();
                const QString id = m.value(QStringLiteral("id")).toString();
                m[QStringLiteral("reachable")] = out.contains(id);
                m[QStringLiteral("path")] = m_phoneDirs.value(id).value(0).toMap().value(QStringLiteral("path")).toString();
                v = m;
            }
            if (phones != m_phones) {
                m_phones = phones;
                emit phonesChanged();
            }
        });
        avail->start(QStringLiteral("kdeconnect-cli"), {QStringLiteral("-a"), QStringLiteral("--id-only")});
    });
    connect(all, &QProcess::errorOccurred, all, &QObject::deleteLater);   // no KDE Connect
    all->start(QStringLiteral("kdeconnect-cli"), {QStringLiteral("-l"), QStringLiteral("--id-name-only")});
}

void FileOps::sendToPhone(const QString &id, const QStringList &paths)
{
    int sent = 0;
    for (const QString &p : paths) {
        if (QFileInfo(p).isDir())
            continue;
        QProcess::startDetached(QStringLiteral("kdeconnect-cli"), {QStringLiteral("-d"), id, QStringLiteral("--share"), p});
        ++sent;
    }
    if (sent < paths.size())
        emit error(tr("Folders cannot be sent to a device. Compress them first."));
}

// the phone's storage over KDE Connect (sshfs under /run/user): mounted on demand, then opened
void FileOps::browsePhone(const QString &id)
{
    const QString object = QStringLiteral("/modules/kdeconnect/devices/") + id + QStringLiteral("/sftp");
    auto message = [object](const char *method) {
        return QDBusMessage::createMethodCall(QStringLiteral("org.kde.kdeconnect"), object,
                                              QStringLiteral("org.kde.kdeconnect.device.sftp"), QString::fromLatin1(method));
    };
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message("mountAndWait"), 30000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, id, message] {
        w->deleteLater();
        const QDBusPendingReply<bool> mounted = *w;
        auto bus = QDBusConnection::sessionBus();
        if (mounted.isError() || !mounted.value()) {
            const QDBusReply<QString> why = bus.call(message("getMountError"), QDBus::Block, 3000);
            emit error(tr("Could not open the files on the device: %1")
                           .arg(mounted.isError() ? mounted.error().message() : why.isValid() && !why.value().isEmpty() ? why.value() : tr("allow file access in KDE Connect on the device")));
            return;
        }
        QVariantList dirs;
        const QDBusMessage reply = bus.call(message("getDirectories"), QDBus::Block, 3000);
        if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()) {
            const QVariantMap map = qdbus_cast<QVariantMap>(reply.arguments().first());
            for (auto it = map.begin(); it != map.end(); ++it)
                dirs.append(QVariantMap{{QStringLiteral("path"), it.key()}, {QStringLiteral("name"), it.value().toString()}});
        }
        if (dirs.isEmpty()) {
            const QDBusReply<QString> point = bus.call(message("mountPoint"), QDBus::Block, 3000);
            if (point.isValid())
                dirs.append(QVariantMap{{QStringLiteral("path"), point.value()}, {QStringLiteral("name"), QString()}});
        }
        if (dirs.isEmpty())
            return;
        m_phoneDirs.insert(id, dirs);
        for (QVariant &v : m_phones) {
            QVariantMap m = v.toMap();
            if (m.value(QStringLiteral("id")).toString() == id) {
                m[QStringLiteral("path")] = dirs.first().toMap().value(QStringLiteral("path"));
                v = m;
            }
        }
        emit phonesChanged();
        emit drivesChanged();                    // the roots
        emit phoneOpened(dirs.first().toMap().value(QStringLiteral("path")).toString());
    });
}

// --------------------------------------------------------------------------- opening

static void keepRecent(QSettings &settings, const QStringList &paths)
{
    QStringList l = settings.value(QStringLiteral("files/recent")).toStringList();
    const QString now = QString::number(QDateTime::currentSecsSinceEpoch()) + QLatin1Char('|');
    for (const QString &p : paths) {
        l.removeIf([&](const QString &e) { return e.section(QLatin1Char('|'), 1) == p; });
        l.prepend(now + p);
    }
    settings.setValue(QStringLiteral("files/recent"), QStringList(l.mid(0, 100)));
}

void FileOps::open(const QStringList &paths)
{
    for (const QString &p : paths)
        QDesktopServices::openUrl(QUrl::fromLocalFile(p));
    keepRecent(m_settings, paths);
}

QStringList FileOps::recent() const
{
    // what other programs noted (freedesktop's list), and what was opened from here
    QHash<QString, qint64> when;
    QFile f(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/recently-used.xbel"));
    if (f.open(QIODevice::ReadOnly)) {
        QXmlStreamReader x(&f);
        while (!x.atEnd()) {
            if (x.readNext() != QXmlStreamReader::StartElement || x.name() != QLatin1String("bookmark"))
                continue;
            const QUrl u(x.attributes().value(QLatin1String("href")).toString());
            if (!u.isLocalFile())
                continue;
            const auto at = [&](const char *a) { return QDateTime::fromString(x.attributes().value(QLatin1String(a)).toString(), Qt::ISODate).toSecsSinceEpoch(); };
            when.insert(u.toLocalFile(), qMax(at("modified"), at("visited")));
        }
    }
    for (const QString &l : m_settings.value(QStringLiteral("files/recent")).toStringList()) {
        const QString p = l.section(QLatin1Char('|'), 1);
        when.insert(p, qMax(when.value(p), l.section(QLatin1Char('|'), 0, 0).toLongLong()));
    }
    QStringList paths = when.keys();
    std::sort(paths.begin(), paths.end(), [&](const QString &a, const QString &b) { return when[a] != when[b] ? when[a] > when[b] : a < b; });
    QStringList out;
    for (const QString &p : std::as_const(paths)) {
        if (out.size() >= 100)
            break;
        if (QFileInfo(p).isFile())
            out.append(p);
    }
    return out;
}

struct DesktopApp { QString id, name; QStringList mimes; };

static const QList<DesktopApp> &desktopApps()
{
    static QList<DesktopApp> apps = [] {
        QList<DesktopApp> list;
        QSet<QString> seen;
        for (const QString &dir : QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation)) {
            QDirIterator it(dir, {QStringLiteral("*.desktop")}, QDir::Files, QDirIterator::Subdirectories);
            while (it.hasNext()) {
                const QString file = it.next();
                const QString id = QDir(dir).relativeFilePath(file).replace(QLatin1Char('/'), QLatin1Char('-'));
                if (seen.contains(id))
                    continue;                       // the user's own entry wins
                seen.insert(id);
                QFile f(file);
                if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
                    continue;
                DesktopApp app{id, {}, {}};
                bool inEntry = false, skip = false;
                while (!f.atEnd()) {
                    const QString l = QString::fromUtf8(f.readLine()).trimmed();
                    if (l.startsWith(QLatin1Char('['))) {
                        inEntry = l == QLatin1String("[Desktop Entry]");
                        continue;
                    }
                    if (!inEntry)
                        continue;
                    if (l.startsWith(QLatin1String("Name=")))
                        app.name = l.mid(5);
                    else if (l.startsWith(QLatin1String("MimeType=")))
                        app.mimes = l.mid(9).split(QLatin1Char(';'), Qt::SkipEmptyParts);
                    else if (l == QLatin1String("Hidden=true") || (l.startsWith(QLatin1String("Type=")) && l != QLatin1String("Type=Application")))
                        skip = true;
                }
                if (!skip && !app.name.isEmpty() && !app.mimes.isEmpty())
                    list.append(app);
            }
        }
        return list;
    }();
    return apps;
}

QVariantList FileOps::appsFor(const QString &path)
{
    static const QMimeDatabase db;
    const QMimeType mime = db.mimeTypeForFile(path);
    QStringList wanted{mime.name()};
    wanted += mime.aliases();
    wanted += mime.allAncestors();

    QProcess q;
    q.start(QStringLiteral("xdg-mime"), {QStringLiteral("query"), QStringLiteral("default"), mime.name()});
    q.waitForFinished(1000);
    const QString def = QString::fromUtf8(q.readAllStandardOutput()).trimmed();

    QVariantList out;
    QSet<QString> have;
    // the default first, then those made for this type, then those for a broader one
    for (int pass = 0; pass < 3; ++pass) {
        for (const DesktopApp &a : desktopApps()) {
            if (have.contains(a.id))
                continue;
            const bool match = pass == 0 ? a.id == def
                             : pass == 1 ? a.mimes.contains(mime.name())
                                         : std::any_of(wanted.begin(), wanted.end(), [&](const QString &m) { return a.mimes.contains(m); });
            if (!match)
                continue;
            have.insert(a.id);
            out.append(QVariantMap{{QStringLiteral("id"), a.id}, {QStringLiteral("name"), a.name},
                                   {QStringLiteral("isDefault"), a.id == def}});
        }
    }
    return out;
}

void FileOps::openWith(const QString &appId, const QStringList &paths)
{
    if (!QProcess::startDetached(QStringLiteral("gtk-launch"), QStringList{appId} + paths))
        emit error(tr("Could not start %1").arg(appId));
    else
        keepRecent(m_settings, paths);
}

void FileOps::setDefaultApp(const QString &appId, const QString &path)
{
    static const QMimeDatabase db;
    if (QProcess::execute(QStringLiteral("xdg-mime"), {QStringLiteral("default"), appId, db.mimeTypeForFile(path).name()}) != 0)
        emit error(tr("Could not change the default application"));
}

void FileOps::terminal(const QString &dir)
{
    const QString term = qEnvironmentVariable("TERMINAL", QStringLiteral("kitty"));
    if (!QProcess::startDetached(term, {}, dir))
        emit error(tr("Could not start the terminal %1. Set $TERMINAL to another one.").arg(term));
}

// --------------------------------------------------------------------------- simple changes

QString FileOps::freeName(const QString &dir, const QString &name) const
{
    return freeNameIn(dir, name);
}

QString FileOps::rename(const QString &path, const QString &newName)
{
    const QString name = newName.trimmed();
    if (name.isEmpty() || name.contains(QLatin1Char('/')) || name == QLatin1String(".") || name == QLatin1String(".."))
        return tr("This name is not valid");
    const QFileInfo fi(path);
    const QString to = fi.absolutePath() + QLatin1Char('/') + name;
    if (to == path)
        return {};
    if (QFileInfo::exists(to) && name.compare(fi.fileName(), Qt::CaseInsensitive) != 0)
        return tr("%1 already exists").arg(name);
    if (!QDir().rename(path, to))
        return tr("Could not rename %1").arg(fi.fileName());
    followRename(path, to);
    record(tr("Rename"), {{Step::Moved, path, to}});
    return {};
}

QString FileOps::makeFolder(const QString &dir, const QString &name)
{
    const QString p = freeNameIn(dir, name);
    if (!QDir().mkdir(p)) {
        emit error(tr("Could not create a folder in %1").arg(dir));
        return {};
    }
    record(tr("New Folder"), {{Step::Appeared, {}, p}});
    return p;
}

QString FileOps::makeFile(const QString &dir, const QString &name)
{
    const QString p = freeNameIn(dir, name);
    QFile f(p);
    if (!f.open(QIODevice::NewOnly)) {
        emit error(tr("Could not create a file in %1").arg(dir));
        return {};
    }
    record(tr("New File"), {{Step::Appeared, {}, p}});
    return p;
}

// --------------------------------------------------------------------------- trash

QString FileOps::trashPath() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/Trash/files");
}

static QString infoFile(const QString &trashed) { return Files::trashInfo(trashed); }

void FileOps::countTrash()
{
    const int n = QDir(trashPath()).entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System).size();
    if (n != m_trashCount) {
        m_trashCount = n;
        emit trashChanged();
    }
}

bool FileOps::trash(const QStringList &paths)
{
    bool ok = true;
    QList<Step> steps;
    for (const QString &p : paths) {
        QString at;
        if (Files::toTrash(p, &at)) {
            steps.append({Step::Vanished, p, at});
        } else {
            ok = false;
            emit error(tr("Could not move %1 to the Trash. Use Delete permanently instead.").arg(QFileInfo(p).fileName()));
        }
    }
    record(tr("Move to Trash"), steps);
    countTrash();
    return ok;
}

QString FileOps::trashOrigin(const QString &trashed) const
{
    QFile f(infoFile(trashed));
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return {};
    while (!f.atEnd()) {
        const QByteArray l = f.readLine().trimmed();
        if (l.startsWith("Path="))
            return QUrl::fromPercentEncoding(l.mid(5));
    }
    return {};
}

bool FileOps::restore(const QStringList &trashed)
{
    bool ok = true;
    QList<Step> steps;
    for (const QString &t : trashed) {
        const QString origin = trashOrigin(t);
        if (origin.isEmpty()) {
            ok = false;
            continue;
        }
        const QFileInfo o(origin);
        QDir().mkpath(o.absolutePath());
        const QString to = freeNameIn(o.absolutePath(), o.fileName());
        if (Files::renameTo(t, to)) {
            QFile::remove(infoFile(t));
            steps.append({Step::Appeared, {}, to});
        } else {
            ok = false;
        }
    }
    record(tr("Restore"), steps);
    if (!ok)
        emit error(tr("Some items could not be restored"));
    countTrash();
    return ok;
}

bool FileOps::deleteForever(const QStringList &paths)
{
    bool ok = true;
    for (const QString &p : paths) {
        const bool inTrash = QFileInfo(p).absolutePath() == trashPath();
        if (removeAny(p)) {
            if (inTrash)
                QFile::remove(infoFile(p));
            setTag({p}, {}, false);
        } else {
            ok = false;
        }
    }
    if (!ok)
        emit error(tr("Some items could not be deleted"));
    countTrash();
    return ok;
}

void FileOps::emptyTrash()
{
    const QDir files(trashPath());
    for (const QString &n : files.entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System))
        removeAny(files.filePath(n));
    QDir info(QFileInfo(trashPath()).absolutePath() + QStringLiteral("/info"));
    for (const QString &n : info.entryList(QDir::Files | QDir::Hidden))
        QFile::remove(info.filePath(n));
    countTrash();
}

// --------------------------------------------------------------------------- jobs

QVariantList FileOps::conflicts(const QStringList &paths, const QString &destDir) const
{
    QVariantList out;
    for (const QString &p : paths) {
        const QFileInfo from(p), at(QDir(destDir).filePath(from.fileName()));
        if (from.absoluteFilePath() == at.absoluteFilePath() || !Files::exists(at.absoluteFilePath()))
            continue;
        const bool merge = from.isDir() && !from.isSymLink() && at.isDir() && !at.isSymLink();
        out.append(QVariantMap{{QStringLiteral("path"), p}, {QStringLiteral("name"), from.fileName()},
                               {QStringLiteral("isDir"), from.isDir()}, {QStringLiteral("canMerge"), merge},
                               {QStringLiteral("size"), from.size()}, {QStringLiteral("modified"), from.lastModified()},
                               {QStringLiteral("there"), QVariantMap{{QStringLiteral("isDir"), at.isDir()}, {QStringLiteral("size"), at.size()},
                                                                     {QStringLiteral("modified"), at.lastModified()}}}});
    }
    return out;
}

static QHash<QString, QString> policyOf(const QVariantMap &m)
{
    QHash<QString, QString> h;
    for (auto it = m.begin(); it != m.end(); ++it)
        h.insert(it.key(), it->toString());
    return h;
}

void FileOps::copy(const QStringList &paths, const QString &destDir, const QVariantMap &policy)
{
    if (!paths.isEmpty())
        enqueue({QStringLiteral("copying"), {}, {}, paths, destDir, policyOf(policy)});
}

void FileOps::move(const QStringList &paths, const QString &destDir, const QVariantMap &policy)
{
    QStringList real;
    for (const QString &p : paths)
        if (QFileInfo(p).absolutePath() != QDir::cleanPath(destDir))   // already there
            real.append(p);
    if (!real.isEmpty())
        enqueue({QStringLiteral("moving"), {}, {}, real, destDir, policyOf(policy)});
}

void FileOps::duplicate(const QStringList &paths)
{
    QHash<QString, QStringList> byFolder;          // a search's results lie in several
    for (const QString &p : paths)
        byFolder[QFileInfo(p).absolutePath()].append(p);
    for (auto it = byFolder.begin(); it != byFolder.end(); ++it)
        copy(it.value(), it.key());
}

void FileOps::link(const QStringList &paths, const QString &destDir)
{
    QList<Step> steps;
    QStringList made;
    for (const QString &p : paths) {
        const QFileInfo fi(p);
        const QString to = freeNameIn(destDir, fi.fileName());
        if (QFile::link(fi.absoluteFilePath(), to)) {
            steps.append({Step::Appeared, {}, to});
            made.append(to);
        } else {
            emit error(tr("Could not create a link to %1").arg(fi.fileName()));
        }
    }
    record(tr("Create Link"), steps);
    if (!made.isEmpty())
        emit finished(QStringLiteral("linking"), made);
}

QString FileOps::renameMany(const QStringList &from, const QStringList &to)
{
    for (const QString &t : to) {
        const QString n = QFileInfo(t).fileName();
        if (n.isEmpty() || n == QLatin1String(".") || n == QLatin1String(".."))
            return tr("A name cannot be empty");
        if (QFile::encodeName(n).size() > 255)
            return tr("A name is too long: %1").arg(n.left(40) + QStringLiteral("…"));
    }
    Transfer t;
    const TransferResult r = t.rename(from, to);
    if (!r.problem.isEmpty())
        return r.problem;
    for (const Step &s : r.steps)
        followRename(s.from, s.to);
    record(tr("Rename"), r.steps);
    if (!r.created.isEmpty())
        emit finished(QStringLiteral("renaming"), r.created);
    return {};
}

// --------------------------------------------------------------------------- undo

void FileOps::record(const QString &label, const QList<Step> &steps)
{
    if (steps.isEmpty())
        return;
    m_undo.append({label, steps});
    while (m_undo.size() > 100)
        m_undo.removeFirst();
    m_redo.clear();
    emit historyChanged();
}

void FileOps::undo()
{
    if (m_undo.isEmpty() || m_running)             // (what runs now would be the thing to undo)
        return;
    Job j{QStringLiteral("undoing"), {}, {}, {}, {}};
    j.change = m_undo.takeLast();
    emit historyChanged();
    enqueue(j);
}

void FileOps::redo()
{
    if (m_redo.isEmpty() || m_running)
        return;
    Job j{QStringLiteral("redoing"), {}, {}, {}, {}};
    j.change = m_redo.takeLast();
    emit historyChanged();
    enqueue(j);
}

static const QStringList kArchiveSuffixes = {
    QStringLiteral("zip"), QStringLiteral("tar"), QStringLiteral("gz"), QStringLiteral("tgz"), QStringLiteral("xz"),
    QStringLiteral("txz"), QStringLiteral("bz2"), QStringLiteral("tbz2"), QStringLiteral("zst"), QStringLiteral("7z"),
    QStringLiteral("rar"), QStringLiteral("cbz"), QStringLiteral("iso")};

bool FileOps::isArchive(const QString &path) const
{
    const QFileInfo fi(path);
    return fi.isFile() && kArchiveSuffixes.contains(fi.suffix().toLower());
}

void FileOps::compress(const QStringList &paths, const QVariantMap &options)
{
    if (paths.isEmpty())
        return;
    const QString format = options.value(QStringLiteral("format"), QStringLiteral("zip")).toString();
    const QString name = options.value(QStringLiteral("name")).toString().trimmed();
    if (name.isEmpty() || name.contains(QLatin1Char('/')))
        return;
    Job j{QStringLiteral("compressing"), {}, {}, paths, freeNameIn(QFileInfo(paths.first()).absolutePath(), name + QLatin1Char('.') + format)};
    j.password = options.value(QStringLiteral("password")).toString();
    enqueue(j);
}

void FileOps::extract(const QString &archive, const QString &destDir, const QString &password)
{
    const QFileInfo fi(archive);
    QString base = fi.fileName();
    for (const QString &s : {QStringLiteral(".tar.gz"), QStringLiteral(".tar.xz"), QStringLiteral(".tar.bz2"), QStringLiteral(".tar.zst")})
        if (base.endsWith(s, Qt::CaseInsensitive))
            base.chop(s.size());
    if (base == fi.fileName())
        base = fi.completeBaseName();
    if (!destDir.isEmpty() && !QFileInfo(destDir).isDir()) {
        emit error(tr("The folder %1 does not exist").arg(destDir));
        return;
    }
    Job j{QStringLiteral("extracting"), {}, {}, {archive}, freeNameIn(destDir.isEmpty() ? fi.absolutePath() : destDir, base)};
    j.password = password;
    j.into = destDir;
    enqueue(j);
}

void FileOps::enqueue(Job job)
{
    if (!job.change.steps.isEmpty()) {
        job.label = job.change.label;
    } else {
        const QFileInfo first(job.sources.first());
        job.label = job.sources.size() == 1 ? first.fileName() + (first.isDir() ? QStringLiteral("/") : QString())
                                            : tr("%1 items").arg(job.sources.size());
        job.destLabel = QFileInfo(job.dest).fileName();
    }
    m_queue.append(job);
    if (!m_running)
        startNext();
    else
        emit jobChanged();
}

void FileOps::startNext()
{
    if (m_queue.isEmpty()) {
        m_running = false;
        m_job = {};
        emit jobChanged();
        return;
    }
    m_job = m_queue.takeFirst();
    m_running = true;
    m_cancel = false;
    m_done = m_total = 0;
    m_bytes = m_bytesTotal = 0;
    m_clock.start();
    emit jobChanged();
    emit jobProgress();
    if (m_job.kind == QLatin1String("compressing") || m_job.kind == QLatin1String("extracting"))
        runArchive();
    else
        runTransfer();
}

double FileOps::jobFraction() const
{
    if (m_bytesTotal > 0)
        return double(m_bytes) / m_bytesTotal;
    return m_total > 0 ? double(m_done) / m_total : -1;
}

int FileOps::jobEta() const
{
    const double f = jobFraction();
    const qint64 ms = m_clock.isValid() ? m_clock.elapsed() : 0;
    if (f <= 0.02 || ms < 1500)
        return -1;
    return int(ms * (1 - f) / f / 1000);
}

void FileOps::cancelJob()
{
    m_cancel = true;
    m_queue.clear();
}

void FileOps::jobDone(bool ok, const QString &message, const QStringList &created)
{
    if (!message.isEmpty())
        emit error(message);
    const QString kind = m_job.kind;
    if (ok || !created.isEmpty())
        emit finished(kind, created);
    countTrash();
    refreshDrives();
    startNext();
}

void FileOps::runTransfer()
{
    const Job job = m_job;
    QThread *t = QThread::create([this, job] {
        Transfer transfer;
        transfer.cancel = &m_cancel;
        transfer.onPlanned = [this](int files, qint64 bytes) {
            QMetaObject::invokeMethod(this, [this, files, bytes] {
                m_total = files;
                m_bytesTotal = bytes;
                emit jobProgress();
            }, Qt::QueuedConnection);
        };
        QElapsedTimer tick;
        transfer.onProgress = [this, &tick](int files, qint64 bytes) {
            if (tick.isValid() && tick.elapsed() < 100)
                return;
            tick.start();
            QMetaObject::invokeMethod(this, [this, files, bytes] {
                m_done = files;
                m_bytes = bytes;
                emit jobProgress();
            }, Qt::QueuedConnection);
        };
        const bool history = !job.change.steps.isEmpty();
        const TransferResult r = history ? transfer.reverse(job.change.steps)
                                         : transfer.run(job.sources, job.dest, job.kind == QLatin1String("moving"), job.policy);
        const bool cancelled = m_cancel;
        QMetaObject::invokeMethod(this, [this, job, r, cancelled, history] {
            for (const Step &s : r.steps)
                if (s.kind == Step::Moved)
                    followRename(s.from, s.to);
            if (!history) {
                record(job.kind == QLatin1String("moving") ? tr("Move") : tr("Copy"), r.steps);
            } else if (!r.steps.isEmpty()) {
                (job.kind == QLatin1String("undoing") ? m_redo : m_undo).append({job.change.label, r.steps});
                emit historyChanged();
            }
            jobDone(r.problem.isEmpty() && !cancelled, cancelled ? QString() : r.problem, r.created);
        }, Qt::QueuedConnection);
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    m_threads.removeAll(nullptr);
    m_threads.append(t);
    t->start();
}

// bsdtar reads and writes them all; 7z does passwords (typed into it, not on its command line, which
// every program could read) and the 7z format
void FileOps::runArchive()
{
    const Job job = m_job;
    const bool packing = job.kind == QLatin1String("compressing");
    const bool seven = !job.password.isEmpty() || (packing && job.dest.endsWith(QLatin1String(".7z")));
    QString typed;
    QStringList args;
    if (packing && seven) {
        const bool zip = job.dest.endsWith(QLatin1String(".zip"));
        args << QStringLiteral("a") << (zip ? QStringLiteral("-tzip") : QStringLiteral("-t7z")) << QStringLiteral("-bd") << QStringLiteral("-y");
        if (!job.password.isEmpty()) {
            args << QStringLiteral("-p") << (zip ? QStringLiteral("-mem=AES256") : QStringLiteral("-mhe=on"));
            typed = job.password + QLatin1Char('\n') + job.password + QLatin1Char('\n');
        }
        args << QStringLiteral("--") << job.dest << job.sources;
    } else if (packing) {
        args << QStringLiteral("-a") << QStringLiteral("-cf") << job.dest;
        for (const QString &p : job.sources) {
            const QFileInfo fi(p);
            args << QStringLiteral("-C") << fi.absolutePath() << QStringLiteral("./") + fi.fileName();
        }
    } else if (!QDir().mkpath(job.dest)) {
        jobDone(false, tr("Could not create the folder %1").arg(job.dest), {});
        return;
    } else if (seven) {
        args << QStringLiteral("x") << QStringLiteral("-bd") << QStringLiteral("-y") << QStringLiteral("-o") + job.dest << QStringLiteral("--") << job.sources.first();
        typed = job.password + QLatin1Char('\n');
    } else {
        args << QStringLiteral("-xf") << job.sources.first() << QStringLiteral("-C") << job.dest;
    }
    auto *p = new QProcess(this);
    p->setProcessChannelMode(QProcess::MergedChannels);
    QProcess::UnixProcessParameters own;          // no terminal to ask for a password on
    own.flags = QProcess::UnixProcessFlag::CreateNewSession;
    p->setUnixProcessParameters(own);
    auto *poll = new QTimer(p);                   // cancelling
    connect(poll, &QTimer::timeout, p, [this, p] { if (m_cancel) p->kill(); });
    poll->start(200);
    auto said = std::make_shared<QByteArray>();
    auto locked = std::make_shared<bool>(false);
    connect(p, &QProcess::readyRead, this, [p, said, locked, seven] {
        said->append(p->readAll());
        if (said->size() > 65536)
            said->remove(0, said->size() - 32768);
        if (!seven && said->contains("passphrase")) {     // bsdtar asks for ever
            *locked = true;
            p->kill();
        }
    });
    connect(p, &QProcess::finished, this, [this, p, job, packing, seven, said, locked](int code, QProcess::ExitStatus st) {
        p->deleteLater();
        said->append(p->readAll());
        const bool ok = st == QProcess::NormalExit && code == 0;
        const QString text = QString::fromUtf8(*said);
        if (!ok && !packing && !m_cancel) {
            static const QRegularExpression wants(QStringLiteral("encrypted|passphrase|password"), QRegularExpression::CaseInsensitiveOption);
            const bool wrong = seven && text.contains(QLatin1String("Wrong password"));
            if (*locked || wrong || (!seven && wants.match(text).hasMatch())) {
                removeAny(job.dest);              // (made for this, and empty or half full)
                jobDone(false, {}, {});
                emit passwordNeeded(job.sources.first(), job.into, wrong);
                return;
            }
        }
        if (!ok) {
            if (packing)
                QFile::remove(job.dest);
            else if (m_cancel || QDir(job.dest).isEmpty())
                removeAny(job.dest);
        }
        QString made = job.dest;
        if (ok && !packing) {
            // an archive of one folder: that folder, not a folder around it
            const QFileInfoList in = QDir(job.dest).entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System);
            if (in.size() == 1 && in.first().isDir() && !in.first().isSymLink()) {
                const QString parent = QFileInfo(job.dest).absolutePath();
                const QString inner = freeNameIn(parent, QStringLiteral(".shade-extract"));
                const QString name = in.first().fileName();
                if (QDir().rename(in.first().absoluteFilePath(), inner) && QDir().rmdir(job.dest)) {
                    made = freeNameIn(parent, name);
                    if (!QDir().rename(inner, made))
                        made = inner;
                }
            }
        }
        if (ok)
            record(packing ? tr("Compress") : tr("Extract"), {{Step::Appeared, {}, made}});
        const QString last = text.trimmed().section(QLatin1Char('\n'), -1).left(160);
        jobDone(ok, ok || m_cancel ? QString() : (packing ? tr("Could not compress the items: %1") : tr("Could not extract the archive: %1")).arg(last),
                ok ? QStringList{made} : QStringList{});
    });
    connect(p, &QProcess::errorOccurred, this, [this, p, job, packing, seven](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;
        p->deleteLater();
        if (!packing)
            QDir().rmdir(job.dest);
        jobDone(false, tr("%1 is not installed").arg(seven ? QStringLiteral("7zip") : QStringLiteral("bsdtar (libarchive)")), {});
    });
    connect(p, &QProcess::started, p, [p, typed] {
        p->write(typed.toUtf8());
        p->closeWriteChannel();
    });
    p->start(seven ? QStringLiteral("7z") : QStringLiteral("bsdtar"), args);
}

// --------------------------------------------------------------------------- clipboard

void FileOps::toClipboard(const QStringList &paths, bool cut)
{
    if (paths.isEmpty())
        return;
    auto *d = new QMimeData;
    QList<QUrl> urls;
    QStringList uris;
    for (const QString &p : paths) {
        urls.append(QUrl::fromLocalFile(p));
        uris.append(QString::fromUtf8(QUrl::fromLocalFile(p).toEncoded()));
    }
    d->setUrls(urls);
    d->setText(paths.join(QLatin1Char('\n')));
    d->setData(QStringLiteral("x-special/gnome-copied-files"),
               ((cut ? QStringLiteral("cut\n") : QStringLiteral("copy\n")) + uris.join(QLatin1Char('\n'))).toUtf8());
    d->setData(QStringLiteral("application/x-kde-cutselection"), cut ? "1" : "0");
    QGuiApplication::clipboard()->setMimeData(d);
}

bool FileOps::clipboardHasFiles() const
{
    const QMimeData *d = QGuiApplication::clipboard()->mimeData();
    if (!d || !d->hasUrls())
        return false;
    const QList<QUrl> urls = d->urls();
    return std::all_of(urls.begin(), urls.end(), [](const QUrl &u) { return u.isLocalFile(); });
}

bool FileOps::clipboardCut() const
{
    const QMimeData *d = QGuiApplication::clipboard()->mimeData();
    if (!d)
        return false;
    return d->data(QStringLiteral("x-special/gnome-copied-files")).startsWith("cut")
        || d->data(QStringLiteral("application/x-kde-cutselection")) == "1";
}

QStringList FileOps::clipboardPaths() const
{
    QStringList paths;
    if (clipboardHasFiles())
        for (const QUrl &u : QGuiApplication::clipboard()->mimeData()->urls())
            paths.append(QDir::cleanPath(u.toLocalFile()));
    return paths;
}

void FileOps::clearClipboard()
{
    QGuiApplication::clipboard()->clear();
}

void FileOps::copyText(const QString &text)
{
    QGuiApplication::clipboard()->setText(text);
}

// --------------------------------------------------------------------------- tags

void FileOps::loadTags()
{
    m_tags.clear();
    m_tagOrder = m_settings.value(QStringLiteral("tags/order")).toStringList();
    for (const QString &t : std::as_const(m_tagOrder))
        m_tags.insert(t, m_settings.value(QStringLiteral("tags/paths/") + QString::fromLatin1(t.toUtf8().toHex())).toStringList());
}

void FileOps::saveTags()
{
    m_settings.remove(QStringLiteral("tags"));
    m_settings.setValue(QStringLiteral("tags/order"), m_tagOrder);
    for (const QString &t : std::as_const(m_tagOrder))
        m_settings.setValue(QStringLiteral("tags/paths/") + QString::fromLatin1(t.toUtf8().toHex()), m_tags.value(t));
    emit tagsChanged();
}

QVariantList FileOps::tags() const
{
    QVariantList out;
    for (int i = 0; i < m_tagOrder.size(); ++i)
        out.append(QVariantMap{{QStringLiteral("name"), m_tagOrder[i]}, {QStringLiteral("color"), i},
                               {QStringLiteral("count"), m_tags.value(m_tagOrder[i]).size()}});
    return out;
}

QStringList FileOps::tagsOf(const QString &path) const
{
    QStringList out;
    for (const QString &t : m_tagOrder)
        if (m_tags.value(t).contains(path))
            out.append(t);
    return out;
}

// tag empty and on false: drop the paths from every tag
void FileOps::setTag(const QStringList &paths, const QString &tag, bool on)
{
    const QString t = tag.trimmed();
    bool changed = false;
    if (t.isEmpty()) {
        if (on)
            return;
        for (auto it = m_tags.begin(); it != m_tags.end(); ++it)
            for (const QString &p : paths)
                changed |= it->removeAll(p) > 0;
    } else {
        if (!m_tagOrder.contains(t)) {
            m_tagOrder.append(t);
            changed = true;
        }
        QStringList &l = m_tags[t];
        for (const QString &p : paths) {
            if (on && !l.contains(p)) { l.append(p); changed = true; }
            if (!on) changed |= l.removeAll(p) > 0;
        }
    }
    for (int i = m_tagOrder.size() - 1; i >= 0; --i) {      // a tag with no files left goes away
        if (m_tags.value(m_tagOrder[i]).isEmpty()) {
            m_tags.remove(m_tagOrder[i]);
            m_tagOrder.removeAt(i);
            changed = true;
        }
    }
    if (changed)
        saveTags();
}

QStringList FileOps::tagged(const QString &tag) const
{
    return m_tags.value(tag);
}

// a renamed or moved file keeps its tags (and so does everything inside a folder)
void FileOps::followRename(const QString &from, const QString &to)
{
    FolderModel::moveOrders(m_settings, from, to);
    bool changed = false;
    for (auto it = m_tags.begin(); it != m_tags.end(); ++it) {
        for (QString &p : *it) {
            if (p == from) { p = to; changed = true; }
            else if (p.startsWith(from + QLatin1Char('/'))) { p = to + p.mid(from.size()); changed = true; }
        }
    }
    if (changed)
        saveTags();
}

// --------------------------------------------------------------------------- a look inside

void FileOps::measure(const QString &dir)
{
    QThread *t = QThread::create([this, dir] {
        qint64 bytes = 0;
        int files = 0;
        QDirIterator it(dir, QDir::Files | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
        while (it.hasNext() && !m_closing.load() && files < 2000000) {
            it.next();
            const QFileInfo fi = it.fileInfo();
            if (!fi.isSymLink()) {
                bytes += fi.size();
                ++files;
            }
        }
        QMetaObject::invokeMethod(this, [this, dir, bytes, files] { emit measured(dir, bytes, files); }, Qt::QueuedConnection);
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    m_threads.removeAll(nullptr);
    m_threads.append(t);
    t->start(QThread::LowPriority);
}

// Text is what reads as text, whatever the name says (.txt, .go, .conf, no extension …): no NUL
// bytes and valid UTF-8 in the first part ("" for anything else).
QString FileOps::readHead(const QString &path, int maxBytes) const
{
    const QFileInfo fi(path);
    if (!fi.isFile())
        return {};
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    const QByteArray head = f.read(maxBytes);
    if (head.contains('\0'))
        return {};
    QStringDecoder utf8(QStringDecoder::Utf8);     // stateful: a character cut at the end isn't an error
    const QString text = utf8(head);
    return utf8.hasError() ? QString() : text;
}

// The file as nvim shows it: its own config and colours (base46's wallpaper theme), treesitter where
// a parser is there, else nvim's syntax files; exported by nvim's tohtml, turned into the rich text Qt
// draws. Cached under ~/.cache/shade-apps/highlight by path, date, size and the nvim theme's date.
static const int kHighlightLines = 1000;

static QString richFromTohtml(const QString &html, bool more)
{
    // .Comment {color: #5b5c4f; font-style: italic}  →  class → inline style (no backgrounds: our card's)
    static const QRegularExpression rule(QStringLiteral("^\\.(\\S+) \\{(.*)\\}$"), QRegularExpression::MultilineOption);
    QHash<QString, QString> styles;
    for (auto it = rule.globalMatch(html); it.hasNext();) {
        const auto m = it.next();
        QStringList keep;
        for (const QString &prop : m.captured(2).split(QLatin1Char(';'), Qt::SkipEmptyParts)) {
            const QString p = prop.trimmed();
            if (p.startsWith(QLatin1String("color")) || p.startsWith(QLatin1String("font-weight"))
                || p.startsWith(QLatin1String("font-style")) || p.startsWith(QLatin1String("text-decoration")))
                keep.append(p);
        }
        styles.insert(m.captured(1), keep.join(QLatin1Char(';')));
    }
    const int a = html.indexOf(QLatin1String("<pre>")), b = html.lastIndexOf(QLatin1String("</pre>"));
    if (a < 0 || b < a)
        return {};
    QString body = html.mid(a + 5, b - a - 5);
    if (body.startsWith(QLatin1Char('\n')))
        body.remove(0, 1);
    static const QRegularExpression span(QStringLiteral("<span class=\"([^\"]*)\">"));
    QString out;
    out.reserve(body.size() * 2);
    int at = 0;
    for (auto it = span.globalMatch(body); it.hasNext();) {
        const auto m = it.next();
        out += QStringView(body).mid(at, m.capturedStart() - at);
        out += QStringLiteral("<span style=\"") + styles.value(m.captured(1)) + QStringLiteral("\">");
        at = m.capturedEnd();
    }
    out += QStringView(body).mid(at);
    // the body's own colour: the Normal text
    static const QRegularExpression bodyColor(QStringLiteral("body \\{[^}]*[^-]color: (#[0-9a-fA-F]{6})"));
    const auto bc = bodyColor.match(html);
    return QStringLiteral("<div style=\"white-space:pre-wrap;%1\">").arg(bc.hasMatch() ? QStringLiteral("color:") + bc.captured(1) : QString())
         + out + (more ? QStringLiteral("<span style=\"color:#888\">…</span>") : QString()) + QStringLiteral("</div>");
}

void FileOps::highlight(const QString &path)
{
    if (m_nvim) {                                  // only the newest matters
        m_nvim->disconnect(this);
        connect(m_nvim, &QProcess::finished, m_nvim, &QObject::deleteLater);
        m_nvim->kill();
    }
    const QFileInfo fi(path);
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + QStringLiteral("/shade-apps/highlight");
    const QFileInfo theme(QDir::homePath() + QStringLiteral("/.config/nvim/lua/themes/wallpaper.lua"));
    const QString key = QString::fromLatin1(QCryptographicHash::hash(
        (path + QString::number(fi.lastModified().toMSecsSinceEpoch()) + QString::number(fi.size())
         + QString::number(theme.lastModified().toMSecsSinceEpoch())).toUtf8(), QCryptographicHash::Sha1).toHex());
    const QString cached = dir + QLatin1Char('/') + key + QStringLiteral(".html");
    if (QFile c(cached); c.open(QIODevice::ReadOnly)) {
        emit highlighted(path, QString::fromUtf8(c.readAll()));
        return;
    }
    QDir().mkpath(dir);
    // the export, by nvim's Lua (tohtml ships as an optional pack, which lazy.nvim may switch off)
    const QString script = dir + QStringLiteral("/tohtml.lua");
    static bool written = false;                   // once a run: a newer shade-files may change it
    if (!written) {
        written = true;
        QFile s(script);
        if (s.open(QIODevice::WriteOnly))
            s.write("pcall(vim.treesitter.start)\n"
                    "local ok, m = pcall(require, 'tohtml')\n"
                    "if not ok then m = dofile(vim.env.VIMRUNTIME .. '/pack/dist/opt/nvim.tohtml/lua/tohtml.lua') end\n"
                    "local last = math.min(vim.api.nvim_buf_line_count(0), tonumber(vim.env.SHADE_HTML_LINES))\n"
                    "vim.fn.writefile(m.tohtml(0, { range = { 1, last } }), vim.env.SHADE_HTML_OUT)\n");
    }
    const QString raw = cached + QStringLiteral(".raw");
    auto *p = new QProcess(this);
    m_nvim = p;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("SHADE_HTML_OUT"), raw);
    env.insert(QStringLiteral("SHADE_HTML_LINES"), QString::number(kHighlightLines));
    p->setProcessEnvironment(env);
    p->setStandardInputFile(QProcess::nullDevice());
    p->setStandardOutputFile(QProcess::nullDevice());
    p->setStandardErrorFile(QProcess::nullDevice());
    QTimer::singleShot(10000, p, [p] { p->kill(); });   // a config that waits for something
    connect(p, &QProcess::finished, this, [this, p, path, raw, cached] {
        p->deleteLater();
        QFile r(raw);
        QString rich;
        if (r.open(QIODevice::ReadOnly)) {
            const QString html = QString::fromUtf8(r.readAll());
            r.close();
            r.remove();
            // more lines than were exported: say so at the end
            int lines = 0;
            if (QFile f(path); f.open(QIODevice::ReadOnly))
                for (const char c : f.read(4 << 20)) lines += c == '\n';
            rich = richFromTohtml(html, lines > kHighlightLines);
            if (QFile c(cached); !rich.isEmpty() && c.open(QIODevice::WriteOnly))
                c.write(rich.toUtf8());
        }
        emit highlighted(path, rich);
    });
    connect(p, &QProcess::errorOccurred, p, [this, p, path](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;
        p->deleteLater();
        emit highlighted(path, QString());        // no nvim: the plain text stays
    });
    p->start(QStringLiteral("nvim"), {QStringLiteral("--headless"), QStringLiteral("-n"), QStringLiteral("-i"), QStringLiteral("NONE"),
                                      QStringLiteral("-c"), QStringLiteral("luafile ") + script, QStringLiteral("-c"), QStringLiteral("qa!"),
                                      QStringLiteral("--"), path});
}

// An archive's names ("a/", "a/b.txt", "./c") as a tree, folders first:
//   ├── a/
//   │   └── b.txt
//   └── c
// at most 400 lines, then "… and N more".
static QString archiveTree(const QStringList &names)
{
    struct Node {
        std::map<QString, std::unique_ptr<Node>> kids;
        bool dir = false;
    } top;
    int entries = 0;
    for (QString n : names) {
        while (n.startsWith(QLatin1String("./")))
            n.remove(0, 2);
        const bool dir = n.endsWith(QLatin1Char('/'));
        const QStringList parts = n.split(QLatin1Char('/'), Qt::SkipEmptyParts);
        Node *at = &top;
        for (int i = 0; i < parts.size(); ++i) {
            auto &k = at->kids[parts[i]];
            if (!k) { k = std::make_unique<Node>(); ++entries; }
            k->dir |= dir || i + 1 < parts.size();
            at = k.get();
        }
    }
    QStringList out;
    const int cap = 400;
    std::function<void(const Node &, const QString &)> walk = [&](const Node &n, const QString &indent) {
        std::vector<std::pair<QString, const Node *>> kids;
        for (const auto &[name, k] : n.kids)
            kids.emplace_back(name, k.get());
        std::stable_sort(kids.begin(), kids.end(), [](const auto &a, const auto &b) {
            if (a.second->dir != b.second->dir)
                return a.second->dir;
            return QString::localeAwareCompare(a.first.toLower(), b.first.toLower()) < 0;
        });
        for (size_t i = 0; i < kids.size() && out.size() < cap; ++i) {
            const bool last = i + 1 == kids.size();
            out << indent + (last ? QStringLiteral("└── ") : QStringLiteral("├── ")) + kids[i].first
                       + (kids[i].second->dir ? QStringLiteral("/") : QString());
            walk(*kids[i].second, indent + (last ? QStringLiteral("    ") : QStringLiteral("│   ")));
        }
    };
    walk(top, QString());
    if (entries > out.size())
        out << QObject::tr("… and %1 more").arg(entries - out.size());
    return out.join(QLatin1Char('\n'));
}

void FileOps::peekArchive(const QString &path)
{
    auto *p = new QProcess(this);
    QTimer::singleShot(5000, p, [p] { p->kill(); });       // a huge archive: what came so far
    connect(p, &QProcess::finished, this, [this, p, path] {
        p->deleteLater();
        const QStringList names = QString::fromUtf8(p->readAllStandardOutput()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        emit archivePeeked(path, archiveTree(names));
    });
    connect(p, &QProcess::errorOccurred, p, [this, p, path](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) { p->deleteLater(); emit archivePeeked(path, QString()); }
    });
    p->start(QStringLiteral("bsdtar"), {QStringLiteral("-tf"), path});
}

QString FileOps::permissions(const QString &path) const
{
    const QFileInfo fi(path);
    const auto p = fi.permissions();
    QString s = fi.isSymLink() ? QStringLiteral("l") : fi.isDir() ? QStringLiteral("d") : QStringLiteral("-");
    s += p & QFile::ReadOwner ? QLatin1Char('r') : QLatin1Char('-');
    s += p & QFile::WriteOwner ? QLatin1Char('w') : QLatin1Char('-');
    s += p & QFile::ExeOwner ? QLatin1Char('x') : QLatin1Char('-');
    s += p & QFile::ReadGroup ? QLatin1Char('r') : QLatin1Char('-');
    s += p & QFile::WriteGroup ? QLatin1Char('w') : QLatin1Char('-');
    s += p & QFile::ExeGroup ? QLatin1Char('x') : QLatin1Char('-');
    s += p & QFile::ReadOther ? QLatin1Char('r') : QLatin1Char('-');
    s += p & QFile::WriteOther ? QLatin1Char('w') : QLatin1Char('-');
    s += p & QFile::ExeOther ? QLatin1Char('x') : QLatin1Char('-');
    return s;
}

// --------------------------------------------------------------------------- git

// a remote's web page: git@github.com:o/r.git, ssh://git@github.com/o/r, https://github.com/o/r.git
// → https://github.com/o/r ("" for anything else: a local path, a host with no known pages)
static QString webOf(QString remote, QString *host)
{
    remote = remote.trimmed();
    if (remote.endsWith(QLatin1String(".git")))
        remote.chop(4);
    QString h, path;
    static const QRegularExpression scp(QStringLiteral("^(?:[^@/]+@)?([^:/]+):(?!//)(.+)$"));
    if (const auto m = scp.match(remote); m.hasMatch()) {
        h = m.captured(1);
        path = m.captured(2);
    } else {
        const QUrl u(remote);
        h = u.host();
        path = u.path();
    }
    while (path.startsWith(QLatin1Char('/')))
        path.remove(0, 1);
    *host = h.contains(QLatin1String("github.com")) ? QStringLiteral("github")
          : h.contains(QLatin1String("gitlab")) ? QStringLiteral("gitlab") : QStringLiteral("git");
    if (*host == QLatin1String("git") || path.isEmpty())
        return {};
    return QStringLiteral("https://") + h + QLatin1Char('/') + path;
}

void FileOps::gitInfo(const QString &path)
{
    QThread *t = QThread::create([this, path] {
        const QFileInfo fi(path);
        const QString dir = fi.isDir() ? fi.absoluteFilePath() : fi.absolutePath();
        auto git = [&dir](const QStringList &args, bool *ok = nullptr) {
            QProcess p;
            p.setWorkingDirectory(dir);
            p.start(QStringLiteral("git"), args);
            const bool done = p.waitForFinished(5000);
            if (!done) {
                p.kill();
                p.waitForFinished();
            }
            if (ok)
                *ok = done && p.exitStatus() == QProcess::NormalExit && p.exitCode() == 0;
            return QString::fromUtf8(p.readAllStandardOutput()).trimmed();
        };
        QVariantMap info;
        bool ok = false;
        const QString root = git({QStringLiteral("rev-parse"), QStringLiteral("--show-toplevel")}, &ok);
        if (ok && !root.isEmpty() && !m_closing.load()) {
            QString branch = git({QStringLiteral("rev-parse"), QStringLiteral("--abbrev-ref"), QStringLiteral("HEAD")});
            const bool detached = branch == QLatin1String("HEAD");
            QString remote = git({QStringLiteral("remote"), QStringLiteral("get-url"), QStringLiteral("origin")}, &ok);
            if (!ok) {
                const QString first = git({QStringLiteral("remote")}).section(QLatin1Char('\n'), 0, 0);
                remote = first.isEmpty() ? QString() : git({QStringLiteral("remote"), QStringLiteral("get-url"), first});
            }
            QString host;
            const QString web = webOf(remote, &host);
            // the last commit that touched it (none: untracked, or a repository with no commits)
            const QStringList last = git({QStringLiteral("log"), QStringLiteral("-1"), QStringLiteral("--format=%H%x1f%s%x1f%an%x1f%at"),
                                          QStringLiteral("--"), fi.absoluteFilePath()}).split(QChar(0x1f));
            const QStringList counts = git({QStringLiteral("rev-list"), QStringLiteral("--left-right"), QStringLiteral("--count"),
                                            QStringLiteral("@{u}...HEAD")}, &ok).split(QLatin1Char('\t'));
            const QString rel = QDir(root).relativeFilePath(fi.absoluteFilePath());
            const QString hash = last.size() == 4 ? last[0] : QString();
            QString url;
            if (!web.isEmpty() && (rel == QLatin1String(".") || !hash.isEmpty())) {
                url = web;
                if (rel != QLatin1String(".")) {
                    const QString ref = detached ? hash : branch;
                    QStringList parts;
                    for (const QString &s : rel.split(QLatin1Char('/')))
                        parts << QString::fromUtf8(QUrl::toPercentEncoding(s));
                    url += (host == QLatin1String("gitlab") ? QLatin1String("/-/") : QLatin1String("/"))
                         + (fi.isDir() ? QLatin1String("tree/") : QLatin1String("blob/"))
                         + QString::fromUtf8(QUrl::toPercentEncoding(ref, "/")) + QLatin1Char('/') + parts.join(QLatin1Char('/'));
                }
            }
            info = {{QStringLiteral("root"), root},
                    {QStringLiteral("name"), web.isEmpty() ? QFileInfo(root).fileName() : web.section(QLatin1Char('/'), 3)},
                    {QStringLiteral("host"), remote.isEmpty() ? QString() : host},
                    {QStringLiteral("branch"), detached ? tr("detached at %1").arg(hash.left(7)) : branch},
                    {QStringLiteral("ahead"), ok && counts.size() == 2 ? counts[1].toInt() : -1},
                    {QStringLiteral("behind"), ok && counts.size() == 2 ? counts[0].toInt() : -1},
                    {QStringLiteral("hash"), hash.left(7)},
                    {QStringLiteral("subject"), last.size() == 4 ? last[1] : QString()},
                    {QStringLiteral("author"), last.size() == 4 ? last[2] : QString()},
                    {QStringLiteral("when"), last.size() == 4 ? last[3].toLongLong() : 0},
                    {QStringLiteral("url"), url}};
        }
        QMetaObject::invokeMethod(this, [this, path, info] { emit gitInfoReady(path, info); }, Qt::QueuedConnection);
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    m_threads.removeAll(nullptr);
    m_threads.append(t);
    t->start(QThread::LowPriority);
}

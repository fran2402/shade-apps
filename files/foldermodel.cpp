#include "foldermodel.h"

#include <QCollator>
#include <QDir>
#include <QFile>
#include <QMimeDatabase>
#include <QThread>
#include <QUrl>
#include <algorithm>

// --------------------------------------------------------------------------- one file

static QString iconFor(const QMimeType &m, bool isDir)
{
    if (isDir)
        return QStringLiteral("folder-simple");
    const QString n = m.name();
    auto is = [&](const char *t) { return m.inherits(QString::fromLatin1(t)); };
    if (n == QLatin1String("application/pdf")) return QStringLiteral("file-pdf");
    if (n == QLatin1String("image/svg+xml")) return QStringLiteral("file-svg");
    if (n.startsWith(QLatin1String("image/"))) return QStringLiteral("file-image");
    if (n.startsWith(QLatin1String("video/"))) return QStringLiteral("file-video");
    if (n.startsWith(QLatin1String("audio/"))) return QStringLiteral("file-audio");
    if (is("application/zip") || is("application/x-tar") || is("application/x-7z-compressed")
        || is("application/x-compressed-tar") || is("application/gzip") || is("application/x-xz")
        || is("application/x-bzip2") || is("application/zstd") || is("application/vnd.rar"))
        return QStringLiteral("file-zip");
    if (is("text/markdown")) return QStringLiteral("file-md");
    if (is("text/x-python") || is("text/x-python3")) return QStringLiteral("file-py");
    if (is("text/javascript") || is("application/javascript")) return QStringLiteral("file-js");
    if (is("application/x-typescript") || is("text/x-typescript")) return QStringLiteral("file-ts");
    if (is("text/x-csrc") || is("text/x-c++src") || is("text/x-chdr") || is("text/x-c++hdr")) return QStringLiteral("file-cpp");
    if (is("text/html")) return QStringLiteral("file-html");
    if (is("text/css")) return QStringLiteral("file-css");
    if (is("application/sql") || is("text/x-sql")) return QStringLiteral("file-sql");
    if (is("text/csv")) return QStringLiteral("file-csv");
    if (is("application/vnd.oasis.opendocument.text") || is("application/msword")
        || is("application/vnd.openxmlformats-officedocument.wordprocessingml.document"))
        return QStringLiteral("file-doc");
    if (is("application/vnd.oasis.opendocument.spreadsheet") || is("application/vnd.ms-excel")
        || is("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"))
        return QStringLiteral("file-xls");
    if (n.startsWith(QLatin1String("text/x-")) || is("application/x-shellscript") || is("application/json")
        || is("application/xml") || is("application/toml") || is("application/x-yaml") || is("text/x-qml"))
        return QStringLiteral("file-code");
    if (is("text/plain")) return QStringLiteral("file-text");
    return QStringLiteral("file");
}

// formats the shared MIME database doesn't name (or names only "plain text")
static QString kindFromSuffix(const QString &suffix)
{
    static const QHash<QString, QString> known = {
        {QStringLiteral("typ"), QStringLiteral("Typst source")},
        {QStringLiteral("toml"), QStringLiteral("TOML")},
        {QStringLiteral("md"), QStringLiteral("Markdown")},
        {QStringLiteral("qml"), QStringLiteral("QML source")},
        {QStringLiteral("lua"), QStringLiteral("Lua script")},
        {QStringLiteral("conf"), QStringLiteral("configuration")},
        {QStringLiteral("log"), QStringLiteral("log")},
    };
    const QString s = suffix.toLower();
    return known.value(s, s.isEmpty() ? QString() : s.toUpper() + QStringLiteral(" file"));
}

static QByteArray readSmall(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.read(65536) : QByteArray();
}

// a folder holding a repository (.git, or a .git file pointing elsewhere: worktrees, submodules):
// where its remote lives and the branch checked out, read from the files (no git process per row)
static void readRepo(FolderModel::Item &it)
{
    QString gitDir = it.path + QLatin1String("/.git");
    const QFileInfo g(gitDir);
    if (g.isFile()) {
        const QByteArray l = readSmall(gitDir).trimmed();
        if (!l.startsWith("gitdir:"))
            return;
        gitDir = QDir(it.path).absoluteFilePath(QString::fromUtf8(l.mid(7).trimmed()));
    } else if (!g.isDir()) {
        return;
    }
    QString common = gitDir;
    if (const QByteArray c = readSmall(gitDir + QLatin1String("/commondir")).trimmed(); !c.isEmpty())
        common = QDir(gitDir).absoluteFilePath(QString::fromUtf8(c));
    const QByteArray head = readSmall(gitDir + QLatin1String("/HEAD")).trimmed();
    if (head.isEmpty())
        return;
    it.branch = head.startsWith("ref: refs/heads/") ? QString::fromUtf8(head.mid(16))
              : head.startsWith("ref: ") ? QString::fromUtf8(head.mid(5)) : QString::fromLatin1(head.left(7));
    // origin's url, else the first remote's
    QString url, first, section;
    for (const QByteArray &raw : readSmall(common + QLatin1String("/config")).split('\n')) {
        const QString l = QString::fromUtf8(raw).trimmed();
        if (l.startsWith(QLatin1Char('[')))
            section = l;
        else if (section.startsWith(QLatin1String("[remote ")) && l.startsWith(QLatin1String("url"))) {
            const QString v = l.section(QLatin1Char('='), 1).trimmed();
            if (first.isEmpty())
                first = v;
            if (section == QLatin1String("[remote \"origin\"]"))
                url = v;
        }
    }
    const QString host = (url.isEmpty() ? first : url).toLower();
    it.repo = host.contains(QLatin1String("github.com")) ? QStringLiteral("github")
            : host.contains(QLatin1String("gitlab")) ? QStringLiteral("gitlab") : QStringLiteral("git");
}

FolderModel::Item describe(const QFileInfo &fi)
{
    static const QMimeDatabase db;                 // thread-safe
    FolderModel::Item it;
    it.name = fi.fileName();
    it.path = fi.absoluteFilePath();
    it.isDir = fi.isDir();
    it.isLink = fi.isSymLink();
    it.hidden = it.name.startsWith(QLatin1Char('.'));
    it.size = it.isDir ? 0 : fi.size();
    it.modified = fi.lastModified();
    if (it.isDir) {
        it.mime = QStringLiteral("inode/directory");
        it.kind = QStringLiteral("folder");
        it.icon = iconFor({}, true);
        readRepo(it);
        return it;
    }
    const QMimeType m = db.mimeTypeForFile(fi, QMimeDatabase::MatchExtension);
    it.mime = m.name();
    it.icon = iconFor(m, false);
    const bool vague = m.isDefault() || (m.name() == QLatin1String("text/plain") && fi.suffix().toLower() != QLatin1String("txt"));
    const QString bySuffix = kindFromSuffix(fi.suffix());
    it.kind = vague && !bySuffix.isEmpty() ? bySuffix : m.comment();
    if (vague && it.icon == QLatin1String("file") && m.name() == QLatin1String("text/plain"))
        it.icon = QStringLiteral("file-code");
    return it;
}

// --------------------------------------------------------------------------- model

FolderModel::FolderModel(QObject *parent) : QAbstractListModel(parent)
{
    m_relist.setSingleShot(true);
    m_relist.setInterval(150);
    connect(&m_relist, &QTimer::timeout, this, [this] { if (m_mode == QLatin1String("folder")) list(); });
    m_gitDelay.setSingleShot(true);
    m_gitDelay.setInterval(300);
    connect(&m_gitDelay, &QTimer::timeout, this, &FolderModel::runGit);
    connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, [this](const QString &d) {
        if (d == m_path || m_expanded.contains(d))
            m_relist.start();
        m_gitDelay.start();
    });
    connect(&m_watch, &QFileSystemWatcher::fileChanged, this, [this] { m_gitDelay.start(); });   // .git/index
}

FolderModel::~FolderModel()
{
    m_searchGen++;
    if (m_walker)
        m_walker->wait();
}

int FolderModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_items.size();
}

QHash<int, QByteArray> FolderModel::roleNames() const
{
    return {{NameRole, "name"}, {PathRole, "path"}, {DirRole, "dir"}, {IsDirRole, "isDir"},
            {IsLinkRole, "isLink"}, {HiddenRole, "hidden"}, {SizeRole, "size"}, {ModifiedRole, "modified"},
            {KindRole, "kind"}, {MimeRole, "mime"}, {IconRole, "icon"}, {GitRole, "git"},
            {SelectedRole, "selected"}, {InContentsRole, "inContents"}, {DepthRole, "depth"},
            {ExpandedRole, "expanded"}, {RepoRole, "repo"}, {BranchRole, "branch"}};
}

QVariant FolderModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_items.size())
        return {};
    const Item &it = m_items[index.row()];
    switch (role) {
    case NameRole: return it.name;
    case PathRole: return it.path;
    case DirRole: return it.dir;
    case IsDirRole: return it.isDir;
    case IsLinkRole: return it.isLink;
    case HiddenRole: return it.hidden;
    case SizeRole: return it.size;
    case ModifiedRole: return it.modified;
    case KindRole: return it.kind;
    case MimeRole: return it.mime;
    case IconRole: return it.icon;
    case GitRole: return it.git;
    case SelectedRole: return m_selected.contains(it.path);
    case InContentsRole: return it.inContents;
    case DepthRole: return it.depth;
    case ExpandedRole: return it.isDir && m_expanded.contains(it.path);
    case RepoRole: return it.repo;
    case BranchRole: return it.branch;
    }
    return {};
}

QVariantMap FolderModel::get(int row) const
{
    QVariantMap m;
    if (row < 0 || row >= m_items.size())
        return m;
    const auto roles = roleNames();
    for (auto r = roles.begin(); r != roles.end(); ++r)
        m.insert(QString::fromLatin1(r.value()), data(index(row), r.key()));
    return m;
}

QVariantMap FolderModel::info(const QString &path) const
{
    const QFileInfo fi(path);
    if (!fi.exists())
        return {};
    const Item it = describe(fi);
    return {{QStringLiteral("name"), it.name.isEmpty() ? path : it.name}, {QStringLiteral("path"), it.path},
            {QStringLiteral("dir"), it.dir}, {QStringLiteral("isDir"), it.isDir}, {QStringLiteral("isLink"), it.isLink},
            {QStringLiteral("hidden"), it.hidden}, {QStringLiteral("size"), it.size}, {QStringLiteral("modified"), it.modified},
            {QStringLiteral("kind"), it.kind}, {QStringLiteral("mime"), it.mime}, {QStringLiteral("icon"), it.icon},
            {QStringLiteral("git"), gitCode(it.path, it.isDir)}, {QStringLiteral("selected"), false},
            {QStringLiteral("inContents"), false}, {QStringLiteral("depth"), 0},
            {QStringLiteral("expanded"), false}, {QStringLiteral("repo"), it.repo},
            {QStringLiteral("branch"), it.branch}};
}

int FolderModel::indexOf(const QString &path) const
{
    for (int i = 0; i < m_items.size(); ++i)
        if (m_items[i].path == path)
            return i;
    return -1;
}

void FolderModel::watch(const QString &dir)
{
    if (!m_watch.directories().isEmpty())
        m_watch.removePaths(m_watch.directories());
    if (!m_watch.files().isEmpty())
        m_watch.removePaths(m_watch.files());
    if (!dir.isEmpty())
        m_watch.addPath(dir);
}

// the folder's own one and those expanded below it; the git files stay
void FolderModel::watchDirs(const QStringList &dirs)
{
    const QStringList now = m_watch.directories();
    for (const QString &d : now)
        if (!dirs.contains(d))
            m_watch.removePath(d);
    for (const QString &d : dirs)
        if (!now.contains(d))
            m_watch.addPath(d);
}

bool FolderModel::setFolder(const QString &path)
{
    QString p = path.startsWith(QLatin1String("file:")) ? QUrl(path).toLocalFile() : path;
    if (p.startsWith(QLatin1Char('~')))
        p = QDir::homePath() + p.mid(1);
    const QFileInfo fi(p);
    if (!fi.isDir()) {
        m_error = fi.exists() ? tr("not a folder: %1").arg(p) : tr("no such folder: %1").arg(p);
        emit pathChanged();
        return false;
    }
    m_searchGen++;
    if (m_rg)
        m_rg->kill();
    const QString canonical = QDir::cleanPath(fi.absoluteFilePath());
    const bool same = canonical == m_path && m_mode == QLatin1String("folder");
    m_path = canonical;
    m_mode = QStringLiteral("folder");
    m_query.clear();
    m_title.clear();
    m_error.clear();
    if (!same) {
        m_selected.clear();
        m_anchor = -1;
        m_expanded.clear();
        m_gitRoot.clear();
        m_branch.clear();
        m_gitStatus.clear();
        m_gitChanges = 0;
        emit gitChanged();
    }
    watch(m_path);
    emit pathChanged();
    list();
    runGit();
    return true;
}

void FolderModel::setList(const QStringList &paths, const QString &title)
{
    m_searchGen++;
    m_mode = QStringLiteral("list");
    m_listPaths = paths;
    m_title = title;
    m_query.clear();
    m_error.clear();
    m_selected.clear();
    m_anchor = -1;
    watch({});
    emit pathChanged();
    list();
}

void FolderModel::refresh()
{
    if (m_mode == QLatin1String("search"))
        search(m_query);
    else
        list();
    runGit();
}

void FolderModel::list()
{
    QList<Item> items;
    if (m_mode == QLatin1String("list")) {
        for (const QString &p : std::as_const(m_listPaths)) {
            const QFileInfo fi(p);
            if (!fi.exists())
                continue;
            Item it = describe(fi);
            it.dir = fi.absolutePath();
            if (passes(it))
                items.append(it);
        }
        sortItems(items);
    } else {
        QStringList watched{m_path};
        items = listDir(m_path, 0, watched);
        watchDirs(watched);
        if (!QFileInfo(m_path).isReadable())
            m_error = tr("can't read %1").arg(m_path);
    }
    apply(items, true);
}

// dir's entries, sorted, each expanded folder followed by its own (watched collects those folders)
QList<FolderModel::Item> FolderModel::listDir(const QString &dir, int depth, QStringList &watched) const
{
    QDir::Filters f = QDir::AllEntries | QDir::NoDotAndDotDot | QDir::System;
    if (m_showHidden)
        f |= QDir::Hidden;
    QList<Item> items;
    const QFileInfoList all = QDir(dir).entryInfoList(f, QDir::NoSort);
    items.reserve(all.size());
    for (const QFileInfo &fi : all) {
        Item it = describe(fi);
        it.depth = depth;
        if (passes(it))
            items.append(it);
    }
    sortItems(items);
    QList<Item> out;
    out.reserve(items.size());
    for (const Item &it : std::as_const(items)) {
        out.append(it);
        if (it.isDir && m_expanded.contains(it.path)) {
            watched.append(it.path);
            out.append(listDir(it.path, depth + 1, watched));
        }
    }
    return out;
}

bool FolderModel::passes(const Item &it) const
{
    if (m_filterRes.isEmpty() || it.isDir)
        return true;
    for (const QRegularExpression &re : std::as_const(m_filterRes))
        if (re.match(it.name).hasMatch())
            return true;
    return false;
}

void FolderModel::setExpanded(int row, bool on)
{
    if (row < 0 || row >= m_items.size() || m_mode != QLatin1String("folder"))
        return;
    const Item parent = m_items[row];
    if (!parent.isDir || on == m_expanded.contains(parent.path))
        return;
    if (on) {
        m_expanded.insert(parent.path);
        QStringList watched{parent.path};
        QList<Item> kids = listDir(parent.path, parent.depth + 1, watched);
        for (Item &it : kids) {
            const QString c = gitCode(it.path, it.isDir);
            it.git = c == QLatin1String("!") ? QString() : c;
        }
        for (const QString &d : std::as_const(watched))
            m_watch.addPath(d);
        if (!kids.isEmpty()) {
            beginInsertRows({}, row + 1, row + int(kids.size()));
            for (int i = 0; i < kids.size(); ++i)
                m_items.insert(row + 1 + i, kids[i]);
            endInsertRows();
            if (m_anchor > row)
                m_anchor += int(kids.size());
        }
    } else {
        m_expanded.remove(parent.path);
        int end = row + 1;
        while (end < m_items.size() && m_items[end].depth > parent.depth)
            ++end;
        bool deselected = false;
        for (int i = row; i < end; ++i) {
            const Item &it = m_items[i];
            if (it.isDir && (i == row || m_expanded.contains(it.path)))
                m_watch.removePath(it.path);
            if (i > row)
                deselected |= m_selected.remove(it.path);
        }
        if (end > row + 1) {
            beginRemoveRows({}, row + 1, end - 1);
            m_items.remove(row + 1, end - row - 1);
            endRemoveRows();
            if (m_anchor >= end)
                m_anchor -= end - row - 1;
            else if (m_anchor > row)
                m_anchor = row;
        }
        if (deselected)
            emit selectionChanged();
    }
    emit dataChanged(index(row), index(row), {ExpandedRole});
    emit countChanged();
}

void FolderModel::collapseAll()
{
    if (m_expanded.isEmpty())
        return;
    m_expanded.clear();
    if (m_mode == QLatin1String("folder"))
        list();
}

void FolderModel::apply(QList<Item> items, bool keepSelection)
{
    beginResetModel();
    m_items = items;
    if (keepSelection) {
        QSet<QString> still;
        for (const Item &it : std::as_const(m_items))
            if (m_selected.contains(it.path))
                still.insert(it.path);
        m_selected = still;
    } else {
        m_selected.clear();
    }
    applyGit();
    endResetModel();
    emit countChanged();
    emit selectionChanged();
    emit relisted();
}

void FolderModel::sortItems(QList<Item> &items) const
{
    QCollator c;
    c.setNumericMode(true);
    c.setCaseSensitivity(Qt::CaseInsensitive);
    const QString key = m_sortKey;
    const bool desc = m_descending;
    std::stable_sort(items.begin(), items.end(), [&](const Item &a, const Item &b) {
        if (a.isDir != b.isDir)
            return a.isDir;                         // folders first, either way round
        int r = 0;
        if (key == QLatin1String("size") && !a.isDir)
            r = a.size < b.size ? -1 : a.size > b.size ? 1 : 0;
        else if (key == QLatin1String("modified"))
            r = a.modified < b.modified ? -1 : a.modified > b.modified ? 1 : 0;
        else if (key == QLatin1String("kind"))
            r = c.compare(a.kind, b.kind);
        else if (key == QLatin1String("git"))
            r = a.git == b.git ? 0 : a.git.isEmpty() ? 1 : b.git.isEmpty() ? -1 : c.compare(a.git, b.git);
        if (r == 0)
            r = c.compare(a.name, b.name);
        if (r == 0)
            r = c.compare(a.dir, b.dir);
        return desc ? r > 0 : r < 0;
    });
}

void FolderModel::setShowHidden(bool on)
{
    if (on == m_showHidden)
        return;
    m_showHidden = on;
    emit showHiddenChanged();
    refresh();
}

void FolderModel::setNameFilters(const QStringList &globs)
{
    if (globs == m_nameFilters)
        return;
    m_nameFilters = globs;
    m_filterRes.clear();
    for (const QString &g : globs)
        m_filterRes.append(QRegularExpression::fromWildcard(g, Qt::CaseInsensitive));
    emit nameFiltersChanged();
    refresh();
}

void FolderModel::setSortKey(const QString &key)
{
    if (key == m_sortKey)
        return;
    m_sortKey = key;
    emit sortChanged();
    resort();
}

void FolderModel::setDescending(bool on)
{
    if (on == m_descending)
        return;
    m_descending = on;
    emit sortChanged();
    resort();
}

// a folder sorts level by level, so it lists again; a search or a list sorts what it has
void FolderModel::resort()
{
    if (m_mode == QLatin1String("folder")) {
        list();
        return;
    }
    QList<Item> items = m_items;
    sortItems(items);
    apply(items, true);
}

// --------------------------------------------------------------------------- search

void FolderModel::search(const QString &query)
{
    const QString q = query.trimmed();
    if (q.isEmpty()) {
        if (m_mode == QLatin1String("search"))
            setFolder(m_path);
        return;
    }
    const int gen = ++m_searchGen;
    if (m_rg) {
        m_rg->disconnect(this);
        m_rg->kill();
        m_rg->deleteLater();
        m_rg = nullptr;
    }
    m_mode = QStringLiteral("search");
    m_query = q;
    m_found.clear();
    m_selected.clear();
    m_anchor = -1;
    emit pathChanged();
    apply({}, false);
    m_searching = 2;
    emit searchingChanged();

    const QString root = m_path;
    auto done = [this, gen](QList<Item> found) {
        if (gen != m_searchGen)
            return;
        QSet<QString> have;
        for (const Item &it : std::as_const(m_found))
            have.insert(it.path);
        for (Item &it : found)
            if (!have.contains(it.path) && passes(it))
                m_found.append(it);
        for (Item &it : m_found)
            it.dir = QDir(m_path).relativeFilePath(QFileInfo(it.path).absolutePath());
        sortItems(m_found);
        apply(m_found, true);
        m_searching = qMax(0, m_searching - 1);
        emit searchingChanged();
    };

    // names: walk the tree on a worker thread (no .git, node_modules, caches)
    const bool hidden = m_showHidden;
    QThread *t = QThread::create([this, gen, root, q, hidden, done] {
        static const QSet<QString> skip = {QStringLiteral(".git"), QStringLiteral("node_modules"),
                                           QStringLiteral("__pycache__"), QStringLiteral(".cache")};
        QList<Item> found;
        QStringList stack{root};
        QDir::Filters f = QDir::AllEntries | QDir::NoDotAndDotDot | QDir::System;
        if (hidden)
            f |= QDir::Hidden;
        while (!stack.isEmpty() && found.size() < 2000 && gen == m_searchGen) {
            const QFileInfoList entries = QDir(stack.takeLast()).entryInfoList(f, QDir::NoSort);
            for (const QFileInfo &fi : entries) {
                if (fi.fileName().contains(q, Qt::CaseInsensitive))
                    found.append(describe(fi));
                if (fi.isDir() && !fi.isSymLink() && !skip.contains(fi.fileName()))
                    stack.append(fi.absoluteFilePath());
            }
        }
        QMetaObject::invokeMethod(this, [done, found] { done(found); }, Qt::QueuedConnection);
    });
    connect(t, &QThread::finished, t, &QObject::deleteLater);
    if (m_walker)
        m_walker->wait();                           // the last search stops at once (generation)
    m_walker = t;
    t->start(QThread::LowPriority);

    // contents: ripgrep, one match per file is enough
    m_rg = new QProcess(this);
    QStringList args{QStringLiteral("-l"), QStringLiteral("-i"), QStringLiteral("-F"),
                     QStringLiteral("--max-count"), QStringLiteral("1"),
                     QStringLiteral("--max-filesize"), QStringLiteral("20M")};
    if (hidden)
        args << QStringLiteral("--hidden");
    args << QStringLiteral("--") << q << root;
    QProcess *rg = m_rg;
    connect(rg, &QProcess::finished, this, [this, rg, done] {
        QList<Item> found;
        const QList<QByteArray> lines = rg->readAllStandardOutput().split('\n');
        for (const QByteArray &l : lines) {
            if (l.isEmpty() || found.size() >= 2000)
                continue;
            Item it = describe(QFileInfo(QString::fromUtf8(l)));
            it.inContents = true;
            found.append(it);
        }
        if (m_rg == rg)
            m_rg = nullptr;
        rg->deleteLater();
        done(found);
    });
    connect(rg, &QProcess::errorOccurred, this, [this, rg, done](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart)
            return;                                 // finished() follows
        if (m_rg == rg)
            m_rg = nullptr;
        rg->deleteLater();
        done({});                                   // no ripgrep: names only
    });
    rg->start(QStringLiteral("rg"), args);
}

// --------------------------------------------------------------------------- selection

qint64 FolderModel::selectedSize() const
{
    qint64 n = 0;
    for (const Item &it : m_items)
        if (m_selected.contains(it.path))
            n += it.size;
    return n;
}

void FolderModel::markSelection()
{
    if (!m_items.isEmpty())
        emit dataChanged(index(0), index(m_items.size() - 1), {SelectedRole});
    emit selectionChanged();
}

void FolderModel::select(int row, int how)
{
    if (row < 0 || row >= m_items.size())
        return;
    const QString p = m_items[row].path;
    if (how == 1) {
        if (!m_selected.remove(p))
            m_selected.insert(p);
        m_anchor = row;
    } else if (how == 2 && m_anchor >= 0 && m_anchor < m_items.size()) {
        m_selected.clear();
        for (int i = qMin(m_anchor, row); i <= qMax(m_anchor, row); ++i)
            m_selected.insert(m_items[i].path);
    } else {
        m_selected = {p};
        m_anchor = row;
    }
    markSelection();
}

void FolderModel::selectPaths(const QStringList &paths)
{
    m_selected.clear();
    for (const QString &p : paths)
        if (indexOf(p) >= 0)
            m_selected.insert(p);
    m_anchor = paths.isEmpty() ? -1 : indexOf(paths.last());
    markSelection();
}

void FolderModel::selectAll()
{
    for (const Item &it : std::as_const(m_items))
        m_selected.insert(it.path);
    markSelection();
}

void FolderModel::clearSelection()
{
    if (m_selected.isEmpty())
        return;
    m_selected.clear();
    markSelection();
}

QStringList FolderModel::selectedPaths() const
{
    QStringList out;
    for (const Item &it : m_items)                 // in the order shown
        if (m_selected.contains(it.path))
            out.append(it.path);
    return out;
}

int FolderModel::firstSelected() const
{
    for (int i = 0; i < m_items.size(); ++i)
        if (m_selected.contains(m_items[i].path))
            return i;
    return -1;
}

// --------------------------------------------------------------------------- git

void FolderModel::runGit()
{
    if (m_git) {
        m_git->disconnect(this);
        m_git->kill();
        m_git->deleteLater();
        m_git = nullptr;
    }
    if (m_path.isEmpty() || m_mode == QLatin1String("list"))
        return;
    auto *head = new QProcess(this);
    m_git = head;
    head->setWorkingDirectory(m_path);
    connect(head, &QProcess::finished, this, [this, head](int code) {
        head->deleteLater();
        if (m_git != head)
            return;
        m_git = nullptr;
        const QStringList out = QString::fromUtf8(head->readAllStandardOutput()).split(QLatin1Char('\n'));
        if (code != 0 || out.size() < 2) {          // not a repository
            const bool had = !m_gitRoot.isEmpty();
            m_gitRoot.clear();
            m_branch.clear();
            m_gitStatus.clear();
            m_gitChanges = 0;
            if (had) {
                applyGit();
                if (!m_items.isEmpty())
                    emit dataChanged(index(0), index(m_items.size() - 1), {GitRole});
                emit gitChanged();
            }
            return;
        }
        const QString root = out[0].trimmed();
        const QString branch = out[1].trimmed();
        if (root != m_gitRoot) {
            for (const QString &f : m_watch.files())
                m_watch.removePath(f);
            for (const char *f : {"/.git/index", "/.git/HEAD"})
                if (QFileInfo::exists(root + QLatin1String(f)))
                    m_watch.addPath(root + QLatin1String(f));
        }
        auto *st = new QProcess(this);
        m_git = st;
        st->setWorkingDirectory(root);
        connect(st, &QProcess::finished, this, [this, st, root, branch] {
            st->deleteLater();
            if (m_git != st)
                return;
            m_git = nullptr;
            m_gitRoot = root;
            m_branch = branch == QLatin1String("HEAD") ? tr("detached") : branch;
            m_gitStatus.clear();
            m_gitChanges = 0;
            const QList<QByteArray> recs = st->readAllStandardOutput().split('\0');
            for (int i = 0; i < recs.size(); ++i) {
                const QByteArray &r = recs[i];
                if (r.size() < 4)
                    continue;
                const char x = r[0], y = r[1];
                const QString p = QString::fromUtf8(r.mid(3));
                QString code;
                if (x == '!' && y == '!') code = QStringLiteral("!");
                else if (x == '?' && y == '?') code = QStringLiteral("U");
                else if (x == 'U' || y == 'U' || (x == 'A' && y == 'A') || (x == 'D' && y == 'D')) code = QStringLiteral("C");
                else if (x == 'A') code = QStringLiteral("A");
                else if (x == 'D' || y == 'D') code = QStringLiteral("D");
                else if (x == 'R' || x == 'C') { code = QStringLiteral("R"); ++i; }   // the old name follows
                else code = QStringLiteral("M");
                m_gitStatus.insert(p, code);
                if (code != QLatin1String("!"))
                    ++m_gitChanges;
            }
            applyGit();
            if (!m_items.isEmpty())
                emit dataChanged(index(0), index(m_items.size() - 1), {GitRole});
            emit gitChanged();
        });
        st->start(QStringLiteral("git"), {QStringLiteral("status"), QStringLiteral("--porcelain=v1"), QStringLiteral("-z"),
                                          QStringLiteral("--ignored"), QStringLiteral("--untracked-files=normal")});
    });
    head->start(QStringLiteral("git"), {QStringLiteral("rev-parse"), QStringLiteral("--show-toplevel"),
                                        QStringLiteral("--abbrev-ref"), QStringLiteral("HEAD")});
}

// the porcelain code that applies to path: its own, an ancestor folder's (untracked or ignored
// as a whole), or for a folder the strongest of what changed inside it
QString FolderModel::gitCode(const QString &path, bool isDir) const
{
    if (m_gitRoot.isEmpty() || !(path == m_gitRoot || path.startsWith(m_gitRoot + QLatin1Char('/'))))
        return {};
    QString rel = QDir(m_gitRoot).relativeFilePath(path);
    if (rel == QLatin1String("."))
        rel.clear();                                // the repository itself: everything is inside
    const QString prefix = rel.isEmpty() ? QString() : rel + QLatin1Char('/');
    if (auto it = m_gitStatus.find(rel); it != m_gitStatus.end())
        return *it;
    if (auto it = m_gitStatus.find(rel + QLatin1Char('/')); it != m_gitStatus.end())
        return *it;
    QString inside;
    for (auto it = m_gitStatus.begin(); it != m_gitStatus.end(); ++it) {
        const QString &k = it.key();
        if (k.endsWith(QLatin1Char('/')) && !rel.isEmpty() && rel.startsWith(k))
            return *it;
        if (isDir && k.startsWith(prefix)) {
            if (*it == QLatin1String("!"))
                continue;
            if (*it != QLatin1String("U"))
                inside = QStringLiteral("M");
            else if (inside.isEmpty())
                inside = QStringLiteral("U");
        }
    }
    return inside;
}

void FolderModel::applyGit()
{
    for (Item &it : m_items) {
        const QString c = gitCode(it.path, it.isDir);
        it.git = c == QLatin1String("!") ? QString() : c;
    }
}

QString FolderModel::gitState(const QString &path) const
{
    if (m_gitRoot.isEmpty() || !(path == m_gitRoot || path.startsWith(m_gitRoot + QLatin1Char('/'))))
        return {};
    const QString c = gitCode(path, QFileInfo(path).isDir());
    static const QHash<QString, QString> words = {
        {QStringLiteral("M"), QStringLiteral("modified")}, {QStringLiteral("A"), QStringLiteral("added")},
        {QStringLiteral("D"), QStringLiteral("deleted")}, {QStringLiteral("R"), QStringLiteral("renamed")},
        {QStringLiteral("C"), QStringLiteral("conflict")}, {QStringLiteral("U"), QStringLiteral("untracked")},
        {QStringLiteral("!"), QStringLiteral("ignored")}};
    return c.isEmpty() ? QStringLiteral("clean") : words.value(c, c);
}

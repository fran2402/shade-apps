#include "textfile.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QPdfWriter>
#include <QProcess>
#include <QQuickItem>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStringDecoder>
#include <QStringEncoder>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>
#include <QUuid>

#include <algorithm>

// more than a text area can lay out in reasonable time
static constexpr qint64 kLargest = 32 * 1024 * 1024;

struct Encoding {
    const char *name;
    QStringConverter::Encoding codec;
    QByteArray mark;            // byte order mark
};
static const QList<Encoding> &encodings()
{
    static const QList<Encoding> all = {
        {"UTF-8", QStringConverter::Utf8, {}},
        {"UTF-8 BOM", QStringConverter::Utf8, QByteArrayLiteral("\xEF\xBB\xBF")},
        {"UTF-16 LE", QStringConverter::Utf16LE, QByteArrayLiteral("\xFF\xFE")},
        {"UTF-16 BE", QStringConverter::Utf16BE, QByteArrayLiteral("\xFE\xFF")},
        {"Latin-1", QStringConverter::Latin1, {}},
    };
    return all;
}
static const Encoding &encodingOf(const QString &name)
{
    for (const Encoding &e : encodings())
        if (name == QLatin1String(e.name))
            return e;
    return encodings().first();
}
static QString lineEndChars(const QString &name)
{
    return name == QLatin1String("CRLF") ? QStringLiteral("\r\n") : name == QLatin1String("CR") ? QStringLiteral("\r") : QStringLiteral("\n");
}
static QByteArray hashOf(const QByteArray &bytes)
{
    return QCryptographicHash::hash(bytes, QCryptographicHash::Sha1);
}
static bool readAll(const QString &path, QByteArray *bytes)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return false;
    *bytes = f.readAll();
    return f.error() == QFileDevice::NoError;
}

// ---------------------------------------------------------------------------- the document

TextFile::TextFile(QObject *parent) : QObject(parent)
{
    m_diskTimer.setSingleShot(true);
    m_diskTimer.setInterval(200);            // a save elsewhere is often several changes
    connect(&m_diskTimer, &QTimer::timeout, this, &TextFile::checkDisk);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, &m_diskTimer, qOverload<>(&QTimer::start));
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_diskTimer, qOverload<>(&QTimer::start));

    m_draftTimer.setSingleShot(true);
    m_draftTimer.setInterval(700);
    connect(&m_draftTimer, &QTimer::timeout, this, &TextFile::keepDraft);

    m_statsTimer.setSingleShot(true);
    m_statsTimer.setInterval(200);
    connect(&m_statsTimer, &QTimer::timeout, this, [this] {
        m_words = 0;
        bool in = false;
        const QString t = text();
        for (const QChar c : t) {
            const bool now = !c.isSpace();
            m_words += now && !in;
            in = now;
        }
        emit statsChanged();
        findMatches();
    });
}

QTextDocument *TextFile::doc() const
{
    return m_document ? m_document->textDocument() : nullptr;
}

void TextFile::setDocument(QQuickTextDocument *document)
{
    if (document == m_document)
        return;
    if (doc())
        doc()->disconnect(this);
    m_document = document;
    if (QTextDocument *d = doc()) {
        d->setDocumentMargin(0);
        // draw only the lines in view: the text area does this by itself for a long text given to it as
        // its `text`, but here it goes into the document, and each key in a long file drew all of it anew
        if (auto *item = qobject_cast<QQuickItem *>(m_document->parent()))
            item->setFlag(QQuickItem::ItemObservesViewport);
        connect(d, &QTextDocument::modificationChanged, this, &TextFile::modifiedChanged);
        connect(d, &QTextDocument::contentsChanged, this, &TextFile::edited);
    }
    emit documentChanged();
}

void TextFile::edited()
{
    // (how the text is drawn changes the document as well, not its text)
    if (m_loading || doc()->revision() == m_revision)
        return;
    m_revision = doc()->revision();
    emit revisionChanged();
    m_statsTimer.start();
    m_draftTimer.start();
    emit cursorPositionChanged();            // the line it is on may be another
}

void TextFile::setCursorPosition(int p)
{
    if (p == m_cursorPosition)
        return;
    m_cursorPosition = p;
    emit cursorPositionChanged();
}

int TextFile::line() const
{
    return doc() ? doc()->findBlock(m_cursorPosition).blockNumber() + 1 : 1;
}
int TextFile::column() const
{
    return doc() ? m_cursorPosition - qMax(0, doc()->findBlock(m_cursorPosition).position()) + 1 : 1;
}
int TextFile::lines() const { return doc() ? doc()->blockCount() : 1; }
int TextFile::characters() const { return doc() ? doc()->characterCount() - 1 : 0; }

int TextFile::linePosition(int line) const
{
    if (!doc())
        return 0;
    return doc()->findBlockByNumber(qBound(1, line, doc()->blockCount()) - 1).position();
}

// (toPlainText() would turn no-break spaces into spaces)
bool TextFile::writePdf(const QString &path, bool formatted) const
{
    QPdfWriter pdf(path);
    pdf.setPageSize(QPageSize(QLocale().measurementSystem() == QLocale::ImperialUSSystem ? QPageSize::Letter : QPageSize::A4));
    pdf.setPageMargins(QMarginsF());
    pdf.setTitle(fileName());
    QTextDocument out;
    QFont font(formatted ? QStringLiteral("sans-serif") : QStringLiteral("monospace"));
    font.setPointSizeF(formatted ? 11 : 10);
    out.setDefaultFont(font);
    if (formatted) {
        out.setBaseUrl(QUrl(folder().toString() + QLatin1Char('/')));
        out.setMarkdown(text());
    } else {
        out.setPlainText(text());
    }
    out.print(&pdf);                 // with margins of 2 cm and page numbers
    return QFileInfo(path).size() > 0;
}

QString TextFile::text() const
{
    if (!doc())
        return {};
    QString t = doc()->toRawText();
    t.replace(QChar::ParagraphSeparator, QLatin1Char('\n'));
    return t;
}

void TextFile::setText(const QString &text)
{
    m_loading = true;
    doc()->setPlainText(text);
    doc()->clearUndoRedoStacks();
    doc()->setModified(false);
    m_loading = false;
    m_revision = doc()->revision();
    emit revisionChanged();
    m_statsTimer.start(0);
}

// only what differs, so the cursor and the view stay where they are
void TextFile::replaceText(const QString &now)
{
    const QString was = text();
    if (was == now)
        return;
    qsizetype head = 0, tail = 0;
    const qsizetype most = qMin(was.size(), now.size());
    while (head < most && was[head] == now[head])
        ++head;
    while (tail < most - head && was[was.size() - 1 - tail] == now[now.size() - 1 - tail])
        ++tail;
    QTextCursor c(doc());
    c.beginEditBlock();
    c.setPosition(int(head));
    c.setPosition(int(was.size() - tail), QTextCursor::KeepAnchor);
    c.insertText(now.mid(head, now.size() - tail - head));
    c.endEditBlock();
}

// ---------------------------------------------------------------------------- the file

QString TextFile::fileName() const
{
    return m_path.isEmpty() ? QStringLiteral("Untitled") : QFileInfo(m_path).fileName();
}
QUrl TextFile::folder() const
{
    return QUrl::fromLocalFile(m_path.isEmpty() ? QDir::homePath() : QFileInfo(m_path).absolutePath());
}
QString TextFile::folderName() const
{
    if (m_path.isEmpty())
        return {};
    const QString dir = QFileInfo(m_path).absolutePath(), home = QDir::homePath();
    return dir == home || dir.startsWith(home + QLatin1Char('/')) ? QLatin1Char('~') + dir.mid(home.size()) : dir;
}
static bool isMarkdown(const QString &path)
{
    const QString end = QFileInfo(path).suffix().toLower();
    return path.isEmpty() || end == QLatin1String("md") || end == QLatin1String("markdown");
}
void TextFile::setMarkdown(bool on)
{
    if (on == m_markdown)
        return;
    m_markdown = on;
    emit markdownChanged();
}
bool TextFile::modified() const { return doc() && doc()->isModified(); }

void TextFile::setEncoding(const QString &e)
{
    const QString name = QLatin1String(encodingOf(e).name);
    if (name == m_encoding)
        return;
    m_encoding = name;
    if (!m_loading && doc() && !(untitled() && doc()->isEmpty())) {
        doc()->setModified(true);
        m_draftTimer.start();
    }
    emit formatChanged();
}
void TextFile::setLineEnd(const QString &e)
{
    if (e == m_lineEnd && !m_inexact)
        return;
    m_lineEnd = e;
    m_inexact = false;                       // chosen: every line gets it
    if (!m_loading && doc() && !(untitled() && doc()->isEmpty())) {
        doc()->setModified(true);
        m_draftTimer.start();
    }
    emit formatChanged();
}

bool TextFile::decode(const QByteArray &bytes, QString *out)
{
    QString name;
    QByteArray body = bytes;
    for (const Encoding &e : encodings())
        if (!e.mark.isEmpty() && bytes.startsWith(e.mark)) {
            name = QLatin1String(e.name);
            body = bytes.mid(e.mark.size());
            break;
        }
    if (name.isEmpty() && bytes.contains('\0'))
        return false;                        // a program, a picture …
    if (name.isEmpty()) {
        QStringDecoder utf8(QStringConverter::Utf8, QStringConverter::Flag::Stateless | QStringConverter::Flag::ConvertInitialBom);
        const QString t = utf8(body);
        Q_UNUSED(t)
        name = utf8.hasError() ? QStringLiteral("Latin-1") : QStringLiteral("UTF-8");
    }
    QStringDecoder in(encodingOf(name).codec, QStringConverter::Flag::Stateless | QStringConverter::Flag::ConvertInitialBom);
    QString t = in(body);

    const qsizetype crlf = t.count(QStringLiteral("\r\n"));
    const qsizetype cr = t.count(QLatin1Char('\r')) - crlf, lf = t.count(QLatin1Char('\n')) - crlf;
    m_encoding = name;
    m_lineEnd = crlf > lf && crlf >= cr ? QStringLiteral("CRLF") : cr > lf ? QStringLiteral("CR") : QStringLiteral("LF");
    t.replace(QStringLiteral("\r\n"), QStringLiteral("\n")).replace(QLatin1Char('\r'), QLatin1Char('\n'));
    *out = t;
    return true;
}

QByteArray TextFile::encode(const QString &text, bool *ok) const
{
    QString t = text;
    if (m_lineEnd != QLatin1String("LF"))
        t.replace(QStringLiteral("\n"), lineEndChars(m_lineEnd));
    const Encoding &e = encodingOf(m_encoding);
    QStringEncoder out(e.codec, QStringConverter::Flag::Stateless);
    const QByteArray body = out(t);
    // (the Latin-1 encoder writes ? for what it lacks, without calling it an error)
    *ok = !out.hasError() && (e.codec != QStringConverter::Latin1
                              || std::all_of(t.cbegin(), t.cend(), [](QChar c) { return c.unicode() < 0x100; }));
    return e.mark + body;
}

bool TextFile::load(const QUrl &url)
{
    if (!doc())
        return false;
    const QString path = QFileInfo(url.isLocalFile() ? url.toLocalFile() : url.toString()).absoluteFilePath();
    const QString name = QFileInfo(path).fileName();
    const QFileInfo info(path);
    QByteArray bytes;
    QString t;
    if (info.isDir()) {
        emit error(tr("%1 is a folder").arg(name));
        return false;
    }
    if (info.exists()) {
        if (info.size() > kLargest) {
            emit error(tr("%1 is too large to edit here (over 32 MB)").arg(name));
            return false;
        }
        if (!readAll(path, &bytes)) {
            emit error(tr("Couldn't open %1: no permission to read it").arg(name));
            return false;
        }
        if (!decode(bytes, &t)) {
            emit error(tr("%1 isn't a text file").arg(name));
            return false;
        }
    } else {
        m_encoding = QStringLiteral("UTF-8");
        m_lineEnd = QStringLiteral("LF");
    }
    dropDraft();
    m_path = path;
    m_diskHash = info.exists() ? hashOf(bytes) : QByteArray();
    setMarkdown(isMarkdown(path));           // before the text: a long one is only read as Markdown if it is
    setText(t);
    // the test of everything above: written now, would it be the same file?
    bool ok = false;
    m_inexact = info.exists() && (encode(text(), &ok) != bytes || !ok);
    setDisk(false, false);
    setRestored(false);
    watch();
    emit fileChanged();
    emit formatChanged();
    emit loaded();

    // unsaved changes a crash left behind
    const QString id = QString::fromLatin1(QCryptographicHash::hash(path.toUtf8(), QCryptographicHash::Sha1).toHex());
    if (QFile::exists(draftDir() + id + QStringLiteral(".json")) && claimDraft(id)) {
        const QJsonObject o = readDraft(id);
        const QString kept = o.value(QStringLiteral("text")).toString();
        if (o.contains(QStringLiteral("text")) && kept != text()) {
            replaceText(kept);
            setRestored(true);
            const QByteArray base = QByteArray::fromHex(o.value(QStringLiteral("disk")).toString().toLatin1());
            setDisk(base != m_diskHash, false);
        } else {
            dropDraft();
        }
    }
    return true;
}

bool TextFile::save()
{
    if (!doc() || m_path.isEmpty())
        return false;
    QByteArray onDisk;
    if (QFile::exists(m_path) && readAll(m_path, &onDisk) && hashOf(onDisk) != m_diskHash) {
        setDisk(true, false);                // written by another program: the user decides
        return false;
    }
    bool ok = false;
    const QString t = text();
    QByteArray bytes = encode(t, &ok);
    bool widened = false;
    if (!ok) {
        const QString was = m_encoding;
        m_encoding = QStringLiteral("UTF-8");
        bytes = encode(t, &ok);
        widened = ok;
        if (!ok) {
            m_encoding = was;
            emit error(tr("Couldn't save %1: it holds a broken character").arg(fileName()));
            return false;
        }
    }
    // written beside it and swapped in whole, through links, keeping the permissions; where the
    // folder can't be written but the file can, straight into the file
    QSaveFile f(m_path);
    f.setDirectWriteFallback(true);
    if (!f.open(QIODevice::WriteOnly) || f.write(bytes) != bytes.size() || !f.commit()) {
        emit error(tr("Couldn't save %1: %2").arg(fileName(), f.errorString()));
        return false;
    }
    m_diskHash = hashOf(bytes);
    m_inexact = false;
    doc()->setModified(false);
    setDisk(false, false);
    setRestored(false);
    dropDraft();
    watch();
    emit formatChanged();
    if (widened)
        emit error(tr("Saved as UTF-8: the old encoding has no room for some of these characters"));
    return true;
}

bool TextFile::saveAs(const QUrl &url)
{
    const QString was = m_path;
    const QByteArray wasHash = m_diskHash;
    m_path = QFileInfo(url.toLocalFile()).absoluteFilePath();
    QByteArray there;
    m_diskHash = readAll(m_path, &there) ? hashOf(there) : QByteArray();   // the dialog asked about replacing it
    const bool done = save();
    if (!done) {
        m_path = was;
        m_diskHash = wasHash;
    } else if (m_path != was) {
        setMarkdown(isMarkdown(m_path));
    }
    emit fileChanged();
    return done;
}

bool TextFile::overwrite()
{
    QByteArray there;
    m_diskHash = readAll(m_path, &there) ? hashOf(there) : QByteArray();
    return save();
}

void TextFile::reload()
{
    QByteArray bytes;
    QString t;
    if (!doc() || m_path.isEmpty() || QFileInfo(m_path).size() > kLargest || !readAll(m_path, &bytes) || !decode(bytes, &t)) {
        if (!m_path.isEmpty())
            emit error(tr("Couldn't read %1").arg(fileName()));
        return;
    }
    replaceText(t);
    m_diskHash = hashOf(bytes);
    bool ok = false;
    m_inexact = encode(text(), &ok) != bytes || !ok;
    doc()->setModified(false);
    setDisk(false, false);
    setRestored(false);
    dropDraft();
    watch();
    emit formatChanged();
}

// the folder too: a file replaced or deleted drops out of the watcher, and comes back through it
void TextFile::watch()
{
    const QStringList old = m_watcher.files() + m_watcher.directories();
    if (!old.isEmpty())
        m_watcher.removePaths(old);
    if (m_path.isEmpty())
        return;
    if (QFile::exists(m_path))
        m_watcher.addPath(m_path);
    m_watcher.addPath(QFileInfo(m_path).absolutePath());
}

void TextFile::checkDisk()
{
    if (m_path.isEmpty())
        return;
    if (!QFile::exists(m_path)) {
        if (!m_diskHash.isEmpty()) {         // it was there
            m_diskHash.clear();
            doc()->setModified(true);
            setDisk(false, true);
            keepDraft();
        }
        return;
    }
    if (!m_watcher.files().contains(m_path))
        m_watcher.addPath(m_path);
    QByteArray bytes;
    if (QFileInfo(m_path).size() > kLargest || !readAll(m_path, &bytes))
        return;
    if (hashOf(bytes) == m_diskHash)
        setDisk(false, false);
    else if (!modified())
        reload();
    else
        setDisk(true, false);
}

void TextFile::setDisk(bool changed, bool missing)
{
    if (changed == m_changedOnDisk && missing == m_missing)
        return;
    m_changedOnDisk = changed;
    m_missing = missing;
    emit diskChanged();
}
void TextFile::setRestored(bool on)
{
    if (on == m_restored)
        return;
    m_restored = on;
    emit restoredChanged();
}

void TextFile::openWindow(const QStringList &args) const
{
    QProcess::startDetached(QCoreApplication::applicationFilePath(), args, QDir::homePath());
}

QStringList TextFile::existing(const QStringList &paths) const
{
    QStringList out;
    for (const QString &p : paths)
        if (p != m_path && QFileInfo(p).isFile())
            out.append(p);
    return out;
}

// ---------------------------------------------------------------------------- drafts

QString TextFile::draftDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::StateLocation) + QStringLiteral("/drafts/");
}

// a draft belongs to one window at a time (a lock held by a window that died doesn't count)
bool TextFile::claimDraft(const QString &id)
{
    if (id == m_draftId)
        return true;
    QDir().mkpath(draftDir());
    QFile::setPermissions(draftDir(), QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    auto lock = std::make_unique<QLockFile>(draftDir() + id + QStringLiteral(".lock"));
    lock->setStaleLockTime(0);
    if (!lock->tryLock(0))
        return false;
    m_draftLock = std::move(lock);
    m_draftId = id;
    return true;
}

QJsonObject TextFile::readDraft(const QString &id) const
{
    QByteArray bytes;
    readAll(draftDir() + id + QStringLiteral(".json"), &bytes);
    return QJsonDocument::fromJson(bytes).object();
}

void TextFile::keepDraft()
{
    m_draftTimer.stop();
    if (!doc())
        return;
    if (!modified() || (untitled() && doc()->isEmpty())) {
        dropDraft();
        return;
    }
    if (m_draftId.isEmpty()) {
        const QString id = untitled() ? QString()
            : QString::fromLatin1(QCryptographicHash::hash(m_path.toUtf8(), QCryptographicHash::Sha1).toHex());
        // the same file open in a second window, or no file: a draft of its own
        if ((id.isEmpty() || !claimDraft(id)) && !claimDraft(QUuid::createUuid().toString(QUuid::WithoutBraces)))
            return;
    }
    const QJsonObject o{{QStringLiteral("path"), m_path},
                        {QStringLiteral("text"), text()},
                        {QStringLiteral("encoding"), m_encoding},
                        {QStringLiteral("lineEnd"), m_lineEnd},
                        {QStringLiteral("disk"), QString::fromLatin1(m_diskHash.toHex())}};
    QSaveFile f(draftDir() + m_draftId + QStringLiteral(".json"));
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
    f.commit();
}

void TextFile::dropDraft()
{
    m_draftTimer.stop();
    if (m_draftId.isEmpty())
        return;
    QFile::remove(draftDir() + m_draftId + QStringLiteral(".json"));
    m_draftId.clear();
    m_draftLock.reset();
}

QVariantList TextFile::drafts() const
{
    QVariantList out;
    const auto files = QDir(draftDir()).entryInfoList({QStringLiteral("*.json")}, QDir::Files, QDir::Time);
    for (const QFileInfo &f : files) {
        const QString id = f.completeBaseName();
        if (id == m_draftId)
            continue;
        QLockFile lock(draftDir() + id + QStringLiteral(".lock"));
        lock.setStaleLockTime(0);
        if (!lock.tryLock(0))
            continue;                        // open in a window
        const QJsonObject o = readDraft(id);
        if (!o.value(QStringLiteral("path")).toString().isEmpty())
            continue;                        // comes back when its file is opened
        const QString title = o.value(QStringLiteral("text")).toString().left(400).simplified().left(60);
        out.append(QVariantMap{{QStringLiteral("id"), id}, {QStringLiteral("title"), title}});
    }
    return out;
}

bool TextFile::restoreUntitled(const QString &wanted)
{
    if (!doc())
        return false;
    QStringList ids;
    if (!wanted.isEmpty())
        ids.append(QFileInfo(wanted).fileName());
    else
        for (const QVariant &d : drafts())
            ids.append(d.toMap().value(QStringLiteral("id")).toString());
    for (const QString &id : std::as_const(ids)) {
        if (!claimDraft(id))
            continue;
        const QJsonObject o = readDraft(id);
        const QString t = o.value(QStringLiteral("text")).toString();
        if (t.isEmpty()) {
            dropDraft();
            continue;
        }
        m_encoding = QLatin1String(encodingOf(o.value(QStringLiteral("encoding")).toString()).name);
        m_lineEnd = o.value(QStringLiteral("lineEnd")).toString(QStringLiteral("LF"));
        setText(t);
        doc()->setModified(true);
        setRestored(true);
        emit formatChanged();
        emit loaded();
        return true;
    }
    return false;
}

void TextFile::discardRestored()
{
    if (!untitled()) {
        if (QFile::exists(m_path))
            reload();
        return;
    }
    setText({});
    setRestored(false);
    dropDraft();
}

// ---------------------------------------------------------------------------- find

void TextFile::setQuery(const QString &q)
{
    if (q == m_query)
        return;
    m_query = q;
    emit searchChanged();
    findMatches();
}
void TextFile::setMatchCase(bool on)
{
    if (on == m_matchCase)
        return;
    m_matchCase = on;
    emit searchChanged();
    findMatches();
}

void TextFile::findMatches()
{
    QList<int> found;
    if (!m_query.isEmpty()) {
        const QString t = text();
        const auto cs = m_matchCase ? Qt::CaseSensitive : Qt::CaseInsensitive;
        for (qsizetype i = t.indexOf(m_query, 0, cs); i >= 0; i = t.indexOf(m_query, i + m_query.size(), cs))
            found.append(int(i));
    }
    if (found == m_matches)
        return;
    m_matches = found;
    emit matchesChanged();
}

int TextFile::matchAt(int position) const
{
    return int(m_matches.indexOf(position));
}

QVariantList TextFile::matchesBetween(int from, int to) const
{
    QVariantList out;
    for (auto it = std::lower_bound(m_matches.cbegin(), m_matches.cend(), from - int(m_query.size())); it != m_matches.cend() && *it <= to; ++it)
        out.append(*it);
    return out;
}

int TextFile::nextMatch(int position, bool backwards) const
{
    if (m_matches.isEmpty())
        return -1;
    if (backwards) {
        for (auto it = m_matches.crbegin(); it != m_matches.crend(); ++it)
            if (*it < position)
                return *it;
        return m_matches.last();
    }
    for (int m : m_matches)
        if (m >= position)
            return m;
    return m_matches.first();
}

int TextFile::replaceAll(const QString &with)
{
    findMatches();                           // of the text as it is now
    if (!doc() || m_matches.isEmpty())
        return 0;
    const int n = int(m_matches.size());
    QTextCursor c(doc());
    c.beginEditBlock();
    for (int i = n - 1; i >= 0; --i) {
        c.setPosition(m_matches[i]);
        c.setPosition(m_matches[i] + int(m_query.size()), QTextCursor::KeepAnchor);
        c.insertText(with);
    }
    c.endEditBlock();
    findMatches();
    return n;
}

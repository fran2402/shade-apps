#include "index.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QThread>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QEventLoop>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QBuffer>
#include <QImage>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QSqlError>
#include <QStorageInfo>
#include <QSqlQuery>
#include <QStringDecoder>
#include <QTimer>
#include <algorithm>
#include <cmath>

namespace {

QString dataDir() { return QDir::homePath() + QStringLiteral("/.local/share/shade/ai"); }

QJsonObject settings()
{
    QFile f(QDir::homePath() + QStringLiteral("/.config/shade/settings.json"));
    return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
}

const QSet<QString> kText = {
    "md", "markdown", "txt", "text", "org", "rst", "typ", "tex", "bib", "py", "c", "h", "cc", "cpp", "hpp", "rs", "go",
    "js", "ts", "qml", "lua", "sh", "zsh", "toml", "yaml", "yml", "ini", "conf", "html", "htm", "csv", "json", "ipynb", "jl", "r", "m", "f90",
};
// pictures are found by what is in them: their tags (the XMP sidecar Photos writes, and the tags
// the vision model suggested, cached by Photos or by this indexer)
const QSet<QString> kImage = {"jpg", "jpeg", "png", "webp", "heic", "heif", "tif", "tiff", "gif", "avif"};

// Photos' suggestion cache: ~/.cache/shade-photos/ai/md5(path|mtime).json {tags, maybe, seconds, path}
QString pictureCache(const QString &path, qint64 mtime)
{
    return QDir::homePath() + QStringLiteral("/.cache/shade-photos/ai/")
         + QString::fromLatin1(QCryptographicHash::hash((path + QLatin1Char('|') + QString::number(mtime)).toUtf8(), QCryptographicHash::Md5).toHex())
         + QStringLiteral(".json");
}

// dc:subject from photo.jpg.xmp
QStringList sidecarTags(const QString &image)
{
    QFile f(image + QStringLiteral(".xmp"));
    if (!f.open(QIODevice::ReadOnly))
        return {};
    const QString x = QString::fromUtf8(f.read(1 << 20));
    const int a = x.indexOf(QStringLiteral("<dc:subject")), b = x.indexOf(QStringLiteral("</dc:subject>"));
    if (a < 0 || b < a)
        return {};
    QStringList out;
    static const QRegularExpression li(QStringLiteral("<rdf:li[^>]*>([^<]*)</rdf:li>"));
    for (auto it = li.globalMatch(x.mid(a, b - a)); it.hasNext();)
        out << it.next().captured(1).trimmed();
    out.removeAll(QString());
    return out;
}

QStringList cachedTags(const QString &file)
{
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    QStringList out;
    for (const QJsonValue &v : QJsonDocument::fromJson(f.readAll()).object().value("tags").toArray())
        out << v.toString();
    return out;
}

const QSet<QString> kSkipDirs = {"node_modules", "build", "target", "__pycache__", "venv", ".venv", "site-packages", "dist", "CMakeFiles"};

QString collapse(QString s)
{
    static const QRegularExpression ws(QStringLiteral("\\s+"));
    return s.replace(ws, QStringLiteral(" ")).trimmed();
}

QString stripHtml(QString s)
{
    static const QRegularExpression drop(QStringLiteral("<(script|style|head)[^>]*>[\\s\\S]*?</\\1>"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression br(QStringLiteral("<(br|/p|/div|/tr|/li|/h\\d)[^>]*>"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression tag(QStringLiteral("<[^>]+>"));
    s.remove(drop);
    s.replace(br, QStringLiteral("\n"));
    s.remove(tag);
    s.replace(QStringLiteral("&nbsp;"), QStringLiteral(" ")).replace(QStringLiteral("&amp;"), QStringLiteral("&"))
        .replace(QStringLiteral("&lt;"), QStringLiteral("<")).replace(QStringLiteral("&gt;"), QStringLiteral(">"))
        .replace(QStringLiteral("&quot;"), QStringLiteral("\"")).replace(QStringLiteral("&#39;"), QStringLiteral("'"));
    return s;
}

// ── a small MIME reader: the readable text of a stored message (.eml)

QString header(const QByteArray &head, const char *name)
{
    // unfold continued lines first
    QByteArray h = head;
    h.replace("\r\n", "\n");
    h.replace("\n ", " ");
    h.replace("\n\t", " ");
    const QByteArray key = QByteArray(name).toLower() + ':';
    for (const QByteArray &line : h.split('\n'))
        if (line.toLower().startsWith(key))
            return QString::fromLatin1(line.mid(key.size()).trimmed());
    return {};
}

QString param(const QString &value, const QString &name)
{
    const QRegularExpression re(name + QStringLiteral("\\s*=\\s*\"?([^\";]+)\"?"), QRegularExpression::CaseInsensitiveOption);
    const auto m = re.match(value);
    return m.hasMatch() ? m.captured(1).trimmed() : QString();
}

QByteArray decodeQP(const QByteArray &in)
{
    QByteArray out;
    out.reserve(in.size());
    for (int i = 0; i < in.size(); i++) {
        if (in[i] == '=' && i + 2 < in.size()) {
            if (in[i + 1] == '\r' || in[i + 1] == '\n') {
                i += in[i + 1] == '\r' && in[i + 2] == '\n' ? 2 : 1;
                continue;
            }
            bool ok = false;
            const int v = in.mid(i + 1, 2).toInt(&ok, 16);
            if (ok) {
                out += char(v);
                i += 2;
                continue;
            }
        }
        out += in[i];
    }
    return out;
}

QString decodePart(const QByteArray &head, const QByteArray &body)
{
    const QString enc = header(head, "content-transfer-encoding").toLower();
    QByteArray raw = enc == QLatin1String("base64") ? QByteArray::fromBase64(body) : enc == QLatin1String("quoted-printable") ? decodeQP(body) : body;
    QString charset = param(header(head, "content-type"), QStringLiteral("charset"));
    if (charset.isEmpty())
        charset = QStringLiteral("utf-8");
    QStringDecoder dec(charset.toLatin1().constData());
    return dec.isValid() ? dec.decode(raw) : QString::fromUtf8(raw);
}

// best text part: text/plain over text/html, depth first
void walk(const QByteArray &msg, QString &plain, QString &html, int depth = 0)
{
    if (depth > 6)
        return;
    int split = msg.indexOf("\r\n\r\n");
    int skip = 4;
    if (split < 0) {
        split = msg.indexOf("\n\n");
        skip = 2;
    }
    if (split < 0)
        return;
    const QByteArray head = msg.left(split), body = msg.mid(split + skip);
    const QString type = header(head, "content-type").toLower();
    if (type.startsWith(QLatin1String("multipart/"))) {
        const QByteArray b = "--" + param(header(head, "content-type"), QStringLiteral("boundary")).toLatin1();
        if (b.size() <= 2)
            return;
        int pos = body.indexOf(b);
        while (pos >= 0 && (plain.isEmpty() || html.isEmpty())) {
            int start = body.indexOf('\n', pos);
            if (start < 0)
                break;
            const int next = body.indexOf(b, start);
            const QByteArray part = body.mid(start + 1, (next < 0 ? body.size() : next) - start - 1);
            walk(part, plain, html, depth + 1);
            pos = next;
            if (next >= 0 && body.mid(next + b.size(), 2) == "--")
                break;
        }
        return;
    }
    if (header(head, "content-disposition").toLower().startsWith(QLatin1String("attachment")))
        return;
    if ((type.isEmpty() || type.startsWith(QLatin1String("text/plain"))) && plain.isEmpty())
        plain = decodePart(head, body);
    else if (type.startsWith(QLatin1String("text/html")) && html.isEmpty())
        html = decodePart(head, body);
}

QString mailText(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    const QByteArray msg = f.read(2 << 20);
    QString plain, html;
    walk(msg, plain, html);
    QString t = !plain.trimmed().isEmpty() ? plain : stripHtml(html);
    // quoted history and signatures say little about this message
    QStringList keep;
    for (const QString &line : t.split(QLatin1Char('\n'))) {
        const QString l = line.trimmed();
        if (l.startsWith(QLatin1Char('>')))
            continue;
        if (l == QLatin1String("--") || (l.startsWith(QLatin1String("On ")) && l.endsWith(QLatin1String("wrote:"))))
            break;
        keep << line;
    }
    return keep.join(QLatin1Char('\n')).trimmed();
}

QByteArray pack(const QVector<float> &v) { return QByteArray(reinterpret_cast<const char *>(v.constData()), v.size() * int(sizeof(float))); }

} // namespace

Index::Index() = default;

bool Index::open()
{
    QDir().mkpath(dataDir());
    m_model = settings().value("ai.model.embed").toString(QStringLiteral("nomic-embed-text:latest"));
    m_db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QStringLiteral("index"));
    m_db.setDatabaseName(dataDir() + QStringLiteral("/index.db"));
    if (!m_db.open()) {
        m_error = m_db.lastError().text();
        return false;
    }
    QSqlQuery q(m_db);
    q.exec(QStringLiteral("PRAGMA journal_mode=WAL"));
    q.exec(QStringLiteral("PRAGMA synchronous=NORMAL"));
    q.exec(QStringLiteral("CREATE TABLE IF NOT EXISTS docs(id INTEGER PRIMARY KEY, uri TEXT UNIQUE, kind TEXT, title TEXT, mtime INTEGER, size INTEGER, meta TEXT)"));
    q.exec(QStringLiteral("CREATE TABLE IF NOT EXISTS chunks(doc INTEGER, n INTEGER, loc TEXT, text TEXT, vec BLOB)"));
    q.exec(QStringLiteral("CREATE INDEX IF NOT EXISTS chunks_doc ON chunks(doc)"));
    q.exec(QStringLiteral("CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT)"));
    // a run stopped half way leaves documents without their pieces: they are read again
    q.exec(QStringLiteral("DELETE FROM docs WHERE id NOT IN (SELECT DISTINCT doc FROM chunks)"));
    // vectors from another model don't compare: a new model starts over
    q.exec(QStringLiteral("SELECT v FROM meta WHERE k='model'"));
    const QString was = q.next() ? q.value(0).toString() : QString();
    if (was != m_model) {
        if (!was.isEmpty())
            clear();
        q.prepare(QStringLiteral("INSERT OR REPLACE INTO meta VALUES('model', ?)"));
        q.addBindValue(m_model);
        q.exec();
    }
    return true;
}

void Index::clear()
{
    QSqlQuery q(m_db);
    q.exec(QStringLiteral("DELETE FROM chunks"));
    q.exec(QStringLiteral("DELETE FROM docs"));
    q.exec(QStringLiteral("VACUUM"));
}

bool Index::embed(const QStringList &texts, bool query, QVector<QVector<float>> &out)
{
    static QNetworkAccessManager net;
    QJsonArray input;
    // nomic's vectors are trained with these prefixes; other models do without
    const bool nomic = m_model.startsWith(QLatin1String("nomic"));
    for (const QString &t : texts)
        input << ((nomic ? (query ? QStringLiteral("search_query: ") : QStringLiteral("search_document: ")) : QString()) + t.left(2400));
    QNetworkRequest req(QUrl(QStringLiteral("http://127.0.0.1:11434/api/embed")));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    req.setTransferTimeout(300000);
    QNetworkReply *r = net.post(req, QJsonDocument(QJsonObject{{"model", m_model}, {"input", input}, {"keep_alive", "10m"}, {"truncate", true}})
                                         .toJson(QJsonDocument::Compact));
    QEventLoop loop;
    QObject::connect(r, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    loop.exec();
    r->deleteLater();
    const QJsonObject o = QJsonDocument::fromJson(r->readAll()).object();
    if (r->error() != QNetworkReply::NoError) {
        m_error = o.value("error").toString(r->errorString());
        return false;
    }
    const QJsonArray vecs = o.value("embeddings").toArray();
    out.clear();
    for (const QJsonValue &v : vecs) {
        const QJsonArray a = v.toArray();
        QVector<float> f(a.size());
        double norm = 0;
        for (int i = 0; i < a.size(); i++) {
            f[i] = float(a[i].toDouble());
            norm += double(f[i]) * f[i];
        }
        norm = std::sqrt(norm);
        if (norm > 0)
            for (float &x : f)
                x = float(x / norm);
        out << f;
    }
    return out.size() == texts.size();
}

// ~1000 characters a chunk, cut at paragraph (or line) ends; `loc` says where ("page 3", "line 40")
QList<Index::Chunk> Index::cut(const QString &text, const QString &loc, int lineBase)
{
    QList<Chunk> out;
    QString cur;
    int curLine = lineBase, line = lineBase;
    const QStringList lines = text.split(QLatin1Char('\n'));
    for (const QString &l : lines) {
        line++;
        if (cur.isEmpty())
            curLine = line;
        cur += l + QLatin1Char('\n');
        if (cur.size() > 1000 && (l.trimmed().isEmpty() || cur.size() > 1600)) {
            if (!collapse(cur).isEmpty())
                out << Chunk{loc.isEmpty() ? QStringLiteral("line %1").arg(curLine) : loc, cur.trimmed()};
            cur.clear();
        }
    }
    if (collapse(cur).size() > 20)
        out << Chunk{loc.isEmpty() ? QStringLiteral("line %1").arg(curLine) : loc, cur.trimmed()};
    return out;
}

QList<Index::Chunk> Index::fileChunks(const QString &path, const QString &suffix) const
{
    QList<Chunk> out;
    if (suffix == QLatin1String("pdf")) {
        QProcess p;
        p.start(QStringLiteral("pdftotext"), {QStringLiteral("-l"), QStringLiteral("40"), QStringLiteral("-enc"), QStringLiteral("UTF-8"), path, QStringLiteral("-")});
        if (!p.waitForFinished(30000)) {
            p.kill();
            return out;
        }
        const QStringList pages = QString::fromUtf8(p.readAllStandardOutput()).split(QLatin1Char('\f'));
        for (int i = 0; i < pages.size() && out.size() < 40; i++)
            for (const Chunk &c : cut(pages[i], QStringLiteral("page %1").arg(i + 1)))
                out << c;
        return out;
    }
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return out;
    QString text = QString::fromUtf8(f.read(1 << 20));
    if (text.contains(QChar(0)))
        return out;   // binary after all
    if (suffix == QLatin1String("html") || suffix == QLatin1String("htm"))
        text = stripHtml(text);
    out = cut(text, {});
    if (out.size() > 40)
        out = out.mid(0, 40);
    return out;
}

bool Index::indexDoc(const QString &uri, const QString &kind, const QString &title, qint64 mtime, qint64 size,
                     const QJsonObject &meta, const QList<Chunk> &chunks)
{
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("SELECT id FROM docs WHERE uri=?"));
    q.addBindValue(uri);
    q.exec();
    if (q.next()) {
        const qint64 id = q.value(0).toLongLong();
        QSqlQuery d(m_db);
        d.prepare(QStringLiteral("DELETE FROM chunks WHERE doc=?"));
        d.addBindValue(id);
        d.exec();
        d.prepare(QStringLiteral("DELETE FROM docs WHERE id=?"));
        d.addBindValue(id);
        d.exec();
    }
    q.prepare(QStringLiteral("INSERT INTO docs(uri, kind, title, mtime, size, meta) VALUES(?,?,?,?,?,?)"));
    q.addBindValue(uri);
    q.addBindValue(kind);
    q.addBindValue(title);
    q.addBindValue(mtime);
    q.addBindValue(size);
    q.addBindValue(QString::fromUtf8(QJsonDocument(meta).toJson(QJsonDocument::Compact)));
    if (!q.exec()) {
        m_error = q.lastError().text();
        return false;
    }
    const qint64 id = q.lastInsertId().toLongLong();
    for (int i = 0; i < chunks.size(); i++)
        m_pending << Pending{id, i, chunks[i].loc, chunks[i].text};
    return m_pending.size() < 32 || flush();
}

// an app waiting on the model comes first: the index is never in a hurry
static void yieldToApps()
{
    QString run = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (run.isEmpty())
        run = QDir::tempPath();
    const QString mine = QStringLiteral("shade-ai-%1.json").arg(QCoreApplication::applicationPid());
    for (int waited = 0; waited < 600; waited++) {   // ten minutes at most, then on anyway
        bool busy = false;
        const qint64 now = QDateTime::currentSecsSinceEpoch();
        for (const QFileInfo &fi : QDir(run + QStringLiteral("/shade-ai")).entryInfoList({QStringLiteral("*.json")}, QDir::Files)) {
            if (fi.fileName() == mine)
                continue;
            QFile f(fi.absoluteFilePath());
            if (!f.open(QIODevice::ReadOnly))
                continue;
            const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
            if (o.value("state").toString() == QLatin1String("thinking") && now - o.value("t").toInteger() < 20)
                busy = true;
        }
        if (!busy)
            return;
        QThread::msleep(1000);
    }
}

bool Index::flush()
{
    while (!m_pending.isEmpty()) {
        yieldToApps();
        const QList<Pending> batch = m_pending.mid(0, 32);
        QStringList texts;
        for (const Pending &p : batch)
            texts << p.text;
        QVector<QVector<float>> vecs;
        if (!embed(texts, false, vecs))
            return false;
        m_db.transaction();
        QSqlQuery q(m_db);
        q.prepare(QStringLiteral("INSERT INTO chunks(doc, n, loc, text, vec) VALUES(?,?,?,?,?)"));
        for (int i = 0; i < batch.size(); i++) {
            q.addBindValue(batch[i].doc);
            q.addBindValue(batch[i].n);
            q.addBindValue(batch[i].loc);
            q.addBindValue(batch[i].text.left(4000));
            q.addBindValue(pack(vecs[i]));
            q.exec();
        }
        m_db.commit();
        m_pending = m_pending.mid(batch.size());
    }
    return true;
}

// one image (scaled down) shown to the vision model with a question; its JSON answer (per `schema`)
static QJsonObject lookAt(QImage img, const QString &model, const QString &prompt, const QJsonObject &schema, double *seconds)
{
    img = img.scaled(896, 896, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    QByteArray jpg;
    QBuffer buf(&jpg);
    buf.open(QIODevice::WriteOnly);
    img.save(&buf, "JPEG", 85);
    const QJsonObject body{{"model", model}, {"stream", false}, {"keep_alive", "5m"}, {"format", schema},
                           {"options", QJsonObject{{"temperature", 0.2}, {"num_predict", 300}}},
                           {"messages", QJsonArray{QJsonObject{{"role", "user"}, {"images", QJsonArray{QString::fromLatin1(jpg.toBase64())}},
                                                               {"content", prompt}}}}};
    static QNetworkAccessManager net;
    QNetworkRequest req(QUrl(QStringLiteral("http://127.0.0.1:11434/api/chat")));
    req.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    req.setTransferTimeout(600000);
    QNetworkReply *r = net.post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    QEventLoop loop;
    QObject::connect(r, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    QElapsedTimer clock;
    clock.start();
    loop.exec();
    r->deleteLater();
    if (seconds)
        *seconds = clock.elapsed() / 1000.0;
    if (r->error() != QNetworkReply::NoError)
        return {};
    const QString content = QJsonDocument::fromJson(r->readAll()).object().value("message").toObject().value("content").toString();
    return QJsonDocument::fromJson(content.toUtf8()).object();
}

static QJsonObject tagsSchema(int max)
{
    return QJsonObject{{"type", "array"}, {"minItems", 1}, {"maxItems", max}, {"items", QJsonObject{{"type", "string"}, {"maxLength", 30}}}};
}

static QStringList cleanTags(const QJsonArray &in)
{
    QStringList tags;
    for (const QJsonValue &v : in) {
        const QString t = v.toString().trimmed().toLower();
        if (!t.isEmpty() && t.size() < 32 && !tags.contains(t))
            tags << t;
    }
    return tags;
}

// the vision model's tags for one picture, kept where Photos looks for them
QStringList Index::describePicture(const QString &path, const QString &model, const QString &cache)
{
    const QImage img(path);
    if (img.isNull())
        return {};
    double seconds = 0;
    const QJsonObject schema{{"type", "object"}, {"required", QJsonArray{"tags"}}, {"properties", QJsonObject{{"tags", tagsSchema(6)}}}};
    const QStringList tags = cleanTags(lookAt(img, model, QStringLiteral("Tag this photo for a personal library: 3 to 6 short lowercase tags (one or two words each) "
                                                                         "for what is plainly in it: the subject, the place or setting, the occasion. JSON only."),
                                              schema, &seconds).value("tags").toArray());
    if (!tags.isEmpty()) {
        QDir().mkpath(QFileInfo(cache).absolutePath());
        QFile f(cache);
        if (f.open(QIODevice::WriteOnly))
            f.write(QJsonDocument(QJsonObject{{"tags", QJsonArray::fromStringList(tags)}, {"maybe", QJsonArray{}},
                                              {"seconds", seconds}, {"path", path}}).toJson());
    }
    return tags;
}

static QString scanCache(const QString &path, qint64 mtime)
{
    return QDir::homePath() + QStringLiteral("/.cache/shade-ai/scans/")
        + QString::fromLatin1(QCryptographicHash::hash((path + QLatin1Char('|') + QString::number(mtime)).toUtf8(), QCryptographicHash::Md5).toHex())
        + QStringLiteral(".json");
}

QJsonObject Index::describeScan(const QString &path, qint64 mtime, const QString &model)
{
    const QString cache = scanCache(path, mtime);
    QFile old(cache);
    if (old.open(QIODevice::ReadOnly))
        return QJsonDocument::fromJson(old.readAll()).object();
    QProcess p;
    p.start(QStringLiteral("pdftoppm"), {QStringLiteral("-f"), QStringLiteral("1"), QStringLiteral("-l"), QStringLiteral("1"),
                                         QStringLiteral("-scale-to"), QStringLiteral("1100"), QStringLiteral("-png"), path});
    if (!p.waitForFinished(60000)) {
        p.kill();
        return {};
    }
    const QImage page = QImage::fromData(p.readAllStandardOutput(), "PNG");
    if (page.isNull())
        return {};
    const QJsonObject schema{{"type", "object"}, {"required", QJsonArray{"about", "tags"}}, {"properties", QJsonObject{
        {"about", QJsonObject{{"type", "string"}, {"maxLength", 240}}}, {"tags", tagsSchema(8)}}}};
    double seconds = 0;
    QJsonObject seen = lookAt(page, model, QStringLiteral(
        "This is the first page of a PDF file that has no text layer. So it can be found by searching, say in English what it is "
        "in one sentence (`about`): the kind of document (a label, a poster, a scanned letter, an invoice, a drawing...), its subject, "
        "and its title or most important words as printed, in their own language. Then 3 to 8 short lowercase English tags. JSON only."),
        schema, &seconds);
    if (seen.value("about").toString().trimmed().isEmpty())
        return {};
    seen.insert("tags", QJsonArray::fromStringList(cleanTags(seen.value("tags").toArray())));
    seen.insert("seconds", seconds);
    seen.insert("path", path);
    QDir().mkpath(QFileInfo(cache).absolutePath());
    QFile f(cache);
    if (f.open(QIODevice::WriteOnly))
        f.write(QJsonDocument(seen).toJson());
    return seen;
}

bool Index::updateFiles(const QStringList &roots, const Progress &progress, int maxFiles)
{
    struct F { QString path, suffix; qint64 mtime, size; };
    QList<F> files;
    for (const QString &rootIn : roots) {
        const QString root = QFileInfo(QDir(rootIn).absolutePath()).canonicalFilePath();
        if (root.isEmpty())
            continue;
        // a cloud or network mount (rclone, sshfs, smb): reading it would download every file
        const QByteArray fs = QStorageInfo(root).fileSystemType();
        if (fs.startsWith("fuse.") || fs == "nfs" || fs == "nfs4" || fs == "cifs" || fs == "smb3")
            continue;
        QStringList stack{root};
        while (!stack.isEmpty() && files.size() < maxFiles) {
            const QDir dir(stack.takeLast());
            for (const QFileInfo &fi : dir.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::NoSymLinks)) {
                const QString name = fi.fileName();
                if (name.startsWith(QLatin1Char('.')))
                    continue;
                if (fi.isDir()) {
                    if (!kSkipDirs.contains(name))
                        stack << fi.absoluteFilePath();
                    continue;
                }
                const QString suf = fi.suffix().toLower();
                if (kImage.contains(suf)) {
                    // changes when the picture or its tags do
                    const qint64 own = fi.lastModified().toSecsSinceEpoch();
                    qint64 m = own;
                    for (const QString &t : {fi.absoluteFilePath() + QStringLiteral(".xmp"), pictureCache(fi.absoluteFilePath(), own)}) {
                        const QFileInfo ti(t);
                        if (ti.exists())
                            m = std::max(m, ti.lastModified().toSecsSinceEpoch());
                    }
                    if (fi.size() > 4096)
                        files << F{fi.absoluteFilePath(), suf, m, fi.size()};
                    continue;
                }
                if (suf == QLatin1String("pdf") ? fi.size() > 80 << 20 : (!kText.contains(suf) || fi.size() > 1 << 20 || fi.size() < 16))
                    continue;
                files << F{fi.absoluteFilePath(), suf, fi.lastModified().toSecsSinceEpoch(), fi.size()};
            }
        }
    }
    // what is indexed already, as it was then
    QHash<QString, QPair<qint64, qint64>> known;
    QSqlQuery q(m_db);
    q.exec(QStringLiteral("SELECT uri, mtime, size FROM docs WHERE kind IN ('file','note','picture')"));
    while (q.next())
        known.insert(q.value(0).toString(), {q.value(1).toLongLong(), q.value(2).toLongLong()});

    QList<F> todo;
    QSet<QString> seen;
    for (const F &f : files) {
        seen.insert(f.path);
        const auto k = known.constFind(f.path);
        if (k == known.cend() || k->first != f.mtime || k->second != f.size)
            todo << f;
    }
    // gone from disk (only under the roots asked about)
    for (auto it = known.cbegin(); it != known.cend(); ++it) {
        if (seen.contains(it.key()))
            continue;
        bool under = false;
        for (const QString &r : roots)
            under = under || it.key().startsWith(QFileInfo(r).canonicalFilePath() + QLatin1Char('/'));
        if (under && !QFileInfo::exists(it.key())) {
            QSqlQuery d(m_db);
            d.prepare(QStringLiteral("DELETE FROM chunks WHERE doc IN (SELECT id FROM docs WHERE uri=?)"));
            d.addBindValue(it.key());
            d.exec();
            d.prepare(QStringLiteral("DELETE FROM docs WHERE uri=?"));
            d.addBindValue(it.key());
            d.exec();
        }
    }
    // pictures without tags get them from the vision model only when Settings → Local AI says so,
    // a few each run (tens of seconds each on the CPU)
    const QJsonObject cfg = settings();
    int describeLeft = cfg.value("ai.index.pictures").toBool(false) && cfg.value("ai.enabled").toBool(true) ? 30 : 0;
    int scansLeft = cfg.value("ai.enabled").toBool(true) ? 10 : 0;
    for (int i = 0; i < todo.size(); i++) {
        const F &f = todo[i];
        if (progress)
            progress(QStringLiteral("files"), i, todo.size());
        if (kImage.contains(f.suffix)) {
            const qint64 own = QFileInfo(f.path).lastModified().toSecsSinceEpoch();
            const QString cache = pictureCache(f.path, own);
            QStringList tags = sidecarTags(f.path) + cachedTags(cache);
            if (tags.isEmpty() && describeLeft > 0) {
                describeLeft--;
                if (progress)
                    progress(QStringLiteral("pictures"), i, todo.size());
                tags = describePicture(f.path, cfg.value("ai.model.vision").toString(QStringLiteral("gemma3:4b")), cache);
            }
            tags.removeDuplicates();
            if (tags.isEmpty())
                continue;            // nothing known about it yet: looked at again next time
            const QFileInfo fi(f.path);
            const QString text = QStringLiteral("picture of %1. %2 in %3").arg(tags.join(QStringLiteral(", ")), fi.fileName(), fi.dir().dirName());
            if (!indexDoc(f.path, QStringLiteral("picture"), fi.fileName(), f.mtime, f.size, QJsonObject{{"tags", QJsonArray::fromStringList(tags)}},
                          {Chunk{QStringLiteral("tags"), text}}))
                return false;
            continue;
        }
        QList<Chunk> chunks = fileChunks(f.path, f.suffix);
        // a PDF without text (a scan, a print file with outlined letters): what its first page shows,
        // from the vision model (once per file version, a few a run: few files are like this); the
        // name at least, so it can be found by that
        QJsonObject meta;
        if (chunks.isEmpty() && f.suffix == QLatin1String("pdf")) {
            const QFileInfo fi(f.path);
            // only new looks count against the few a run (ones described before come from the cache)
            const bool known = QFileInfo::exists(scanCache(f.path, fi.lastModified().toSecsSinceEpoch()));
            if (!known && scansLeft <= 0 && cfg.value("ai.enabled").toBool(true))
                continue;            // looked at in a later run
            QJsonObject seen;
            if (known || scansLeft > 0) {
                if (!known)
                    scansLeft--;
                if (progress)
                    progress(QStringLiteral("scans"), i, todo.size());
                seen = describeScan(f.path, fi.lastModified().toSecsSinceEpoch(), cfg.value("ai.model.vision").toString(QStringLiteral("gemma3:4b")));
            }
            QString name = fi.completeBaseName();
            name.replace(QRegularExpression(QStringLiteral("[_\\-.]+")), QStringLiteral(" "));
            QStringList tags;
            for (const QJsonValue &v : seen.value("tags").toArray())
                tags << v.toString();
            const QString about = seen.value("about").toString().trimmed();
            chunks << Chunk{QStringLiteral("page 1"), (about.isEmpty() ? QStringLiteral("PDF without text") : about)
                                                     + (tags.isEmpty() ? QString() : QStringLiteral(" (") + tags.join(QStringLiteral(", ")) + QLatin1Char(')'))
                                                     + QStringLiteral(". File %1 in %2").arg(name.trimmed(), fi.dir().dirName())};
            if (!about.isEmpty())
                meta.insert("scan", true);
        }
        // a note is any markdown / text file a person wrote; the rest are files
        const bool note = f.suffix == QLatin1String("md") || f.suffix == QLatin1String("txt") || f.suffix == QLatin1String("org");
        if (!indexDoc(f.path, note ? QStringLiteral("note") : QStringLiteral("file"), QFileInfo(f.path).fileName(), f.mtime, f.size, meta, chunks))
            return false;
    }
    if (!flush())
        return false;
    if (progress)
        progress(QStringLiteral("files"), todo.size(), todo.size());
    return true;
}

bool Index::updateMail(int months, const Progress &progress)
{
    const QString base = QDir::homePath() + QStringLiteral("/.local/share/shade-organizer");
    if (!QFileInfo::exists(base + QStringLiteral("/mail.db")))
        return true;
    QSqlDatabase mail = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QStringLiteral("mail"));
    mail.setDatabaseName(base + QStringLiteral("/mail.db"));
    mail.setConnectOptions(QStringLiteral("QSQLITE_OPEN_READONLY;QSQLITE_BUSY_TIMEOUT=5000"));
    if (!mail.open())
        return true;
    QSet<QString> known;
    QSqlQuery k(m_db);
    k.exec(QStringLiteral("SELECT uri FROM docs WHERE kind='mail'"));
    while (k.next())
        known.insert(k.value(0).toString());

    struct M { QString acct, folder, key, date, fromName, fromAddr, subject, snippet; qint64 uid; };
    QList<M> todo;
    {
        QSqlQuery q(mail);
        q.prepare(QStringLiteral("SELECT acct, folder, uid, key, date, fromName, fromAddr, subject, snippet FROM msgs "
                                 "WHERE date >= ? AND draft = 0 ORDER BY date DESC"));
        q.addBindValue(QDateTime::currentDateTime().addMonths(-months).toString(Qt::ISODate));
        q.exec();
        QSet<QString> taken;
        while (q.next()) {
            const M m{q.value(0).toString(), q.value(1).toString(), q.value(3).toString(), q.value(4).toString(), q.value(5).toString(),
                      q.value(6).toString(), q.value(7).toString(), q.value(8).toString(), q.value(2).toLongLong()};
            const QString uri = QStringLiteral("mail:") + m.acct + QLatin1Char('/') + m.key;
            // the same message in several folders (Gmail labels): once, preferring the inbox
            if (known.contains(uri) || taken.contains(uri))
                continue;
            taken.insert(uri);
            todo << m;
        }
    }
    for (int i = 0; i < todo.size(); i++) {
        const M &m = todo[i];
        if (progress && i % 8 == 0)
            progress(QStringLiteral("mail"), i, todo.size());
        const QString acctDir = QString::fromLatin1(QCryptographicHash::hash(m.acct.toUtf8(), QCryptographicHash::Md5).toHex().left(10));
        const QString path = base + QStringLiteral("/store/") + acctDir + QLatin1Char('/') + m.key.right(2) + QLatin1Char('/') + m.key + QStringLiteral(".eml");
        QString body = mailText(path);
        if (body.isEmpty())
            body = m.snippet;
        const QString text = QStringLiteral("Mail from %1 <%2>, %3\nSubject: %4\n\n%5").arg(m.fromName, m.fromAddr, m.date.left(16), m.subject, body.left(3000));
        QList<Chunk> chunks = cut(text, QStringLiteral("message"));
        if (chunks.size() > 3)
            chunks = chunks.mid(0, 3);
        const QJsonObject meta{{"acct", m.acct}, {"folder", m.folder}, {"uid", m.uid}, {"from", m.fromName.isEmpty() ? m.fromAddr : m.fromName}, {"date", m.date}};
        if (!indexDoc(QStringLiteral("mail:") + m.acct + QLatin1Char('/') + m.key, QStringLiteral("mail"), m.subject, 0, 0, meta, chunks))
            return false;
    }
    mail.close();
    if (!flush())
        return false;
    if (progress)
        progress(QStringLiteral("mail"), todo.size(), todo.size());
    return true;
}

bool Index::update(const QStringList &roots, int mailMonths, const Progress &progress)
{
    if (!updateFiles(roots, progress))
        return false;
    if (mailMonths > 0 && !updateMail(mailMonths, progress))
        return false;
    QSqlQuery q(m_db);
    q.prepare(QStringLiteral("INSERT OR REPLACE INTO meta VALUES('updated', ?)"));
    q.addBindValue(QString::number(QDateTime::currentSecsSinceEpoch()));
    q.exec();
    return true;
}

QJsonArray Index::search(const QString &query, int k, const QString &under, const QStringList &kinds)
{
    QVector<QVector<float>> qv;
    if (!embed({query}, true, qv) || qv.isEmpty())
        return {};
    const QVector<float> &v = qv[0];
    QString sql = QStringLiteral("SELECT c.doc, c.loc, c.text, c.vec, d.uri, d.kind, d.title, d.meta, d.mtime FROM chunks c JOIN docs d ON d.id = c.doc WHERE 1");
    if (!under.isEmpty())
        sql += QStringLiteral(" AND d.uri LIKE ?");
    if (!kinds.isEmpty())
        sql += QStringLiteral(" AND d.kind IN ('") + kinds.join(QStringLiteral("','")) + QStringLiteral("')");
    QSqlQuery q(m_db);
    q.setForwardOnly(true);
    q.prepare(sql);
    if (!under.isEmpty())
        q.addBindValue(QFileInfo(under).canonicalFilePath() + QStringLiteral("/%"));
    q.exec();
    struct Hit { double score; QString loc, text, uri, kind, title, meta; qint64 mtime; };
    QHash<qint64, Hit> best;
    while (q.next()) {
        const QByteArray blob = q.value(3).toByteArray();
        const int n = blob.size() / int(sizeof(float));
        if (n != v.size())
            continue;
        const float *f = reinterpret_cast<const float *>(blob.constData());
        double s = 0;
        for (int i = 0; i < n; i++)
            s += double(f[i]) * v[i];
        const qint64 doc = q.value(0).toLongLong();
        auto it = best.find(doc);
        if (it == best.end() || s > it->score)
            best.insert(doc, Hit{s, q.value(1).toString(), q.value(2).toString(), q.value(4).toString(), q.value(5).toString(),
                                 q.value(6).toString(), q.value(7).toString(), q.value(8).toLongLong()});
    }
    QList<Hit> hits = best.values();
    std::sort(hits.begin(), hits.end(), [](const Hit &a, const Hit &b) { return a.score > b.score; });
    QJsonArray out;
    for (int i = 0; i < hits.size() && i < k; i++) {
        const Hit &h = hits[i];
        out << QJsonObject{{"uri", h.uri}, {"kind", h.kind}, {"title", h.title}, {"loc", h.loc}, {"score", std::round(h.score * 1000) / 1000},
                           {"snippet", collapse(h.text).left(260)}, {"text", h.text}, {"mtime", h.mtime},
                           {"meta", QJsonDocument::fromJson(h.meta.toUtf8()).object()}};
    }
    return out;
}

QJsonObject Index::stats()
{
    QJsonObject o{{"model", m_model}};
    QSqlQuery q(m_db);
    q.exec(QStringLiteral("SELECT kind, COUNT(*) FROM docs GROUP BY kind"));
    while (q.next())
        o.insert(q.value(0).toString(), q.value(1).toInt());
    q.exec(QStringLiteral("SELECT COUNT(*) FROM chunks"));
    if (q.next())
        o.insert("chunks", q.value(0).toInt());
    q.exec(QStringLiteral("SELECT v FROM meta WHERE k='updated'"));
    if (q.next())
        o.insert("updated", q.value(0).toString().toLongLong());
    qint64 bytes = 0;
    for (const QString &suffix : {QString(), QStringLiteral("-wal")})
        bytes += QFileInfo(dataDir() + QStringLiteral("/index.db") + suffix).size();
    o.insert("bytes", double(bytes));
    return o;
}

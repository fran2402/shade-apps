#include "office.h"

#include <QBuffer>
#include <QClipboard>
#include <QCoreApplication>
#include <QFile>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QImageReader>
#include <QInputMethod>
#include <QJsonDocument>
#include <QMimeData>
#include <QProcess>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QRawFont>
#include <QSGImageNode>
#include <QUrl>

// parts the grid and the charts read as they are: thousands of cells are nothing for bindings
static bool isRaw(const QString &key) { return key == QLatin1String("window"); }

Office::Office(const QStringList &keys, QObject *parent) : QObject(parent)
{
    for (const QString &k : keys)
        m_state.insert(k, QVariant());
    m_engine = so_new(&Office::hear, this);
}

Office::~Office()
{
    so_free(m_engine);      // waits for the worker: it never calls hear() again
}

// on the engine's thread: read there, handed over here
void Office::hear(void *user, int kind, uint64_t id, const char *json, const uint8_t *pixels, int w, int h)
{
    auto *o = static_cast<Office *>(user);
    if (kind == 2) {
        const QString key = QString::fromUtf8(json);
        QImage img = QImage(pixels, w, h, w * 4, QImage::Format_RGBA8888_Premultiplied).copy();
        QMetaObject::invokeMethod(o, [o, key, img] {
            if (o->m_watchers.value(key) > 0) {
                o->m_pictures.insert(key, img);
                emit o->pictureChanged(key);
            }
        }, Qt::QueuedConnection);
        return;
    }
    const QJsonObject v = QJsonDocument::fromJson(QByteArray(json)).object();
    if (kind == 0) {
        QMetaObject::invokeMethod(o, [o, id, v] { o->answered(id, v); }, Qt::QueuedConnection);
        return;
    }
    QList<std::pair<QString, QVariant>> parts;
    QList<std::pair<QString, QJsonObject>> raws;
    for (auto it = v.begin(); it != v.end(); ++it) {
        if (isRaw(it.key()))
            raws.append({it.key(), it.value().toObject()});
        else
            parts.append({it.key(), it.value().toVariant()});
    }
    QMetaObject::invokeMethod(o, [o, parts, raws] {
        for (const auto &[k, r] : raws) {
            o->m_raw.insert(k, r);
            emit o->rawChanged(k);
        }
        for (const auto &[k, p] : parts)
            o->m_state.insert(k, p);
    }, Qt::QueuedConnection);
}

void Office::answered(quint64 id, const QJsonObject &a)
{
    QJSValue then = m_waiting.take(id);
    const QString error = a.value(QLatin1String("error")).toString();
    if (then.isCallable()) {
        if (QQmlEngine *e = qmlEngine(this)) {
            const QJSValue r = then.call({e->toScriptValue(a.value(QLatin1String("value")).toVariant()), QJSValue(error)});
            if (r.isError())
                qWarning("%s:%d: %s", qPrintable(r.property(QStringLiteral("fileName")).toString()), r.property(QStringLiteral("lineNumber")).toInt(), qPrintable(r.toString()));
        }
        return;
    }
    if (!error.isEmpty())
        emit failed(error, a.value(QLatin1String("what")).toString());
}

// what QML hands over may still be its own object
static QByteArray json(const QVariant &v)
{
    const QVariant plain = v.canConvert<QJSValue>() ? v.value<QJSValue>().toVariant() : v;
    return QJsonDocument(QJsonObject::fromVariantMap(plain.toMap())).toJson(QJsonDocument::Compact);
}

void Office::ask(const QString &what, const QVariant &arg, const QJSValue &then)
{
    quint64 id = 0;
    if (then.isCallable()) {
        id = m_next++;
        m_waiting.insert(id, then);
    }
    so_ask(m_engine, id, what.toUtf8().constData(), json(arg).constData());
}

void Office::run(const QString &id, const QVariant &params, const QJSValue &then)
{
    const QVariant plain = params.canConvert<QJSValue>() ? params.value<QJSValue>().toVariant() : params;
    ask(QStringLiteral("run"), QVariantMap{{QStringLiteral("id"), id}, {QStringLiteral("params"), plain.toMap()}}, then);
}

void Office::watch(const QString &key, const QVariantMap &arg)
{
    ++m_watchers[key];
    QVariantMap a = arg;
    a.insert(QStringLiteral("key"), key);
    ask(QStringLiteral("watch"), a);
}

void Office::unwatch(const QString &key)
{
    if (--m_watchers[key] > 0)
        return;
    m_watchers.remove(key);
    m_pictures.remove(key);
    ask(QStringLiteral("unwatch"), QVariantMap{{QStringLiteral("key"), key}});
}

void Office::toClipboard(const QVariantMap &what) const
{
    auto *m = new QMimeData;
    m->setText(what.value(QStringLiteral("text")).toString());
    if (const QString h = what.value(QStringLiteral("html")).toString(); !h.isEmpty())
        m->setHtml(h);
    if (const QString r = what.value(QStringLiteral("rtf")).toString(); !r.isEmpty())
        m->setData(QStringLiteral("text/rtf"), r.toLatin1());
    QGuiApplication::clipboard()->setMimeData(m);
}

QVariantMap Office::clipboard() const
{
    const QMimeData *m = QGuiApplication::clipboard()->mimeData();
    QVariantMap out;
    if (!m)
        return out;
    if (m->hasText())
        out.insert(QStringLiteral("text"), m->text());
    if (m->hasHtml())
        out.insert(QStringLiteral("html"), m->html());
    if (m->hasFormat(QStringLiteral("text/rtf")))
        out.insert(QStringLiteral("rtf"), QString::fromLatin1(m->data(QStringLiteral("text/rtf"))));
    // a copied picture comes with a file name or an address as text at most
    if (m->hasImage() && !m->hasHtml() && !m->hasFormat(QStringLiteral("text/rtf"))) {
        QByteArray png;
        QBuffer b(&png);
        b.open(QIODevice::WriteOnly);
        if (qvariant_cast<QImage>(m->imageData()).save(&b, "PNG"))
            out.insert(QStringLiteral("image"), QString::fromLatin1(png.toBase64()));
    }
    return out;
}

QString Office::base64(const QString &file) const
{
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly) || f.size() > (64 << 20))
        return {};
    return QString::fromLatin1(f.readAll().toBase64());
}

QString Office::fontKind(const QString &family) const
{
    static QHash<QString, QString> known;
    if (const auto it = known.constFind(family); it != known.constEnd())
        return *it;
    QString kind;
    if (QFontDatabase::hasFamily(family)) {
        const QRawFont f = QRawFont::fromFont(QFont(family));
        const QByteArray os2 = f.fontTable("OS/2");
        const int serif = os2.size() > 34 && os2.at(32) == 2 ? os2.at(33) : 0;      // PANOSE
        if (!f.fontTable("MATH").isEmpty())
            kind = QStringLiteral("math");
        else if (QFontDatabase::isFixedPitch(family) || family.contains(QLatin1String("Mono")))
            kind = QStringLiteral("mono");
        else if (family.contains(QLatin1String("Sans")) || serif >= 11)
            kind = QStringLiteral("sans");
        else if (family.contains(QLatin1String("Serif")) || (serif >= 2 && serif <= 10))
            kind = QStringLiteral("serif");
    }
    known.insert(family, kind);
    return kind;
}

void Office::openAnother(const QString &path) const
{
    QProcess::startDetached(QCoreApplication::applicationFilePath(), path.isEmpty() ? QStringList() : QStringList{path});
}

// ── a picture

Shot::Shot(QQuickItem *parent) : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    connect(this, &Shot::askedChanged, this, &Shot::again);
}

Shot::~Shot()
{
    if (m_office && !m_watched.isEmpty())
        m_office->unwatch(m_watched);
}

void Shot::componentComplete()
{
    QQuickItem::componentComplete();
    again();
}

void Shot::again()
{
    if (!isComponentComplete() || !m_office || m_key.isEmpty())
        return;
    if (m_watched.isEmpty())
        connect(m_office, &Office::pictureChanged, this, [this](const QString &key) {
            if (key != m_key)
                return;
            const bool first = m_image.isNull();
            m_image = m_office->picture(key);
            m_fresh = true;
            update();
            if (first)
                emit readyChanged();
        });
    const QString was = std::exchange(m_watched, m_key);
    m_office->watch(m_key, m_arg);
    if (!was.isEmpty())
        m_office->unwatch(was);
    if (was == m_key)
        return;
    // another item may show the same one already: nothing new comes for it then
    const bool had = ready();
    m_image = m_office->picture(m_key);
    m_fresh = true;
    update();
    if (had != ready())
        emit readyChanged();
}

QSGNode *Shot::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *n = static_cast<QSGImageNode *>(old);
    if (m_image.isNull() || width() <= 0 || height() <= 0) {
        delete n;
        return nullptr;
    }
    if (!n) {
        n = window()->createImageNode();
        n->setOwnsTexture(true);
        n->setFiltering(QSGTexture::Linear);
        m_fresh = true;
    }
    if (m_fresh) {
        n->setTexture(window()->createTextureFromImage(m_image));
        n->setSourceRect(QRectF(QPointF(0, 0), n->texture()->textureSize()));
        m_fresh = false;
    }
    n->setRect(boundingRect());
    return n;
}

// ── typing

Typing::Typing(QQuickItem *parent) : QQuickItem(parent)
{
    setFlag(ItemAcceptsInputMethod);
    connect(this, &Typing::caretChanged, this, [this] {
        if (hasActiveFocus())
            updateInputMethod(Qt::ImCursorRectangle);
    });
}

QString Typing::name(int key)
{
    switch (key) {
    case Qt::Key_Left: return QStringLiteral("Left");
    case Qt::Key_Right: return QStringLiteral("Right");
    case Qt::Key_Up: return QStringLiteral("Up");
    case Qt::Key_Down: return QStringLiteral("Down");
    case Qt::Key_Home: return QStringLiteral("Home");
    case Qt::Key_End: return QStringLiteral("End");
    case Qt::Key_PageUp: return QStringLiteral("PageUp");
    case Qt::Key_PageDown: return QStringLiteral("PageDown");
    case Qt::Key_Backspace: return QStringLiteral("Backspace");
    case Qt::Key_Delete: return QStringLiteral("Delete");
    case Qt::Key_Return:
    case Qt::Key_Enter: return QStringLiteral("Return");
    case Qt::Key_Tab: return QStringLiteral("Tab");
    case Qt::Key_Backtab: return QStringLiteral("Tab");
    default: return {};
    }
}

static bool forShortcuts(const QKeyEvent *e, const QString &name)
{
    const bool ctrl = e->modifiers() & (Qt::ControlModifier | Qt::MetaModifier);
    if (name.isEmpty())
        return ctrl || (e->modifiers() & Qt::AltModifier);
    // Ctrl+Tab and Ctrl+PgUp/PgDn go through views, Shift+Delete is the window's
    return ctrl && (name == QLatin1String("Tab") || name.startsWith(QLatin1String("Page")));
}

bool Typing::event(QEvent *e)
{
    // letters typed here are never a shortcut, nor are the keys that move the caret
    if (e->type() == QEvent::ShortcutOverride) {
        auto *k = static_cast<QKeyEvent *>(e);
        const QString n = name(k->key());
        if (!forShortcuts(k, n) && (!n.isEmpty() || (!k->text().isEmpty() && k->text().at(0).isPrint()))) {
            e->accept();
            return true;
        }
    }
    return QQuickItem::event(e);
}

void Typing::keyPressEvent(QKeyEvent *e)
{
    const QString n = name(e->key());
    const bool ctrl = e->modifiers() & Qt::ControlModifier, shift = e->modifiers() & Qt::ShiftModifier, alt = e->modifiers() & Qt::AltModifier;
    if (forShortcuts(e, n)) {
        // AltGr writes letters with both held: other ones than the key alone
        const QString t = e->text();
        if (n.isEmpty() && ctrl && alt && !t.isEmpty() && t.at(0).isPrint() && t.at(0).toUpper().unicode() != e->key())
            emit typed(t);
        else if (m_space && e->key() == Qt::Key_Space)
            emit pressed(QStringLiteral("Space"), ctrl, shift, alt);
        else
            e->ignore();
        return;
    }
    if (m_space && e->key() == Qt::Key_Space && shift) {
        emit pressed(QStringLiteral("Space"), ctrl, shift, alt);
        return;
    }
    if (!n.isEmpty())
        emit pressed(n, ctrl, shift || e->key() == Qt::Key_Backtab, alt);
    else if (const QString t = e->text(); !t.isEmpty() && t.at(0).isPrint())
        emit typed(t);
    else
        e->ignore();
}

void Typing::inputMethodEvent(QInputMethodEvent *e)
{
    if (!e->commitString().isEmpty())
        emit typed(e->commitString());
    if (e->preeditString() != m_preedit) {
        m_preedit = e->preeditString();
        emit preeditChanged();
    }
    e->accept();
}

QVariant Typing::inputMethodQuery(Qt::InputMethodQuery q) const
{
    switch (q) {
    case Qt::ImEnabled: return true;
    case Qt::ImCursorRectangle: return m_caret;
    case Qt::ImHints: return int(Qt::ImhMultiLine | Qt::ImhNoAutoUppercase);
    default: return QQuickItem::inputMethodQuery(q);
    }
}

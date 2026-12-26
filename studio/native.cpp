#include "native.h"

#include <QClipboard>
#include <QFile>
#include <QGuiApplication>
#include <QKeySequence>
#include <QMimeData>
#include <QQmlContext>
#include <QQmlEngine>
#include <QTabletEvent>

namespace {
const QString Mark = QStringLiteral("application/x-shade-studio-copy");
const QString Svg = QStringLiteral("image/svg+xml");
}

void Native::copyOut(const QString &png, const QString &svg, const QString &mark)
{
    QFile f(png);
    if (!f.open(QIODevice::ReadOnly))
        return;
    auto *m = new QMimeData;
    m->setData(QStringLiteral("image/png"), f.readAll());
    f.close();
    f.remove();
    if (!svg.isEmpty())
        m->setData(Svg, svg.toUtf8());
    m->setData(Mark, mark.toUtf8());
    QGuiApplication::clipboard()->setMimeData(m);
}

QString Native::mark() const
{
    const QMimeData *m = QGuiApplication::clipboard()->mimeData();
    return m ? QString::fromUtf8(m->data(Mark)) : QString();
}

// what this program put there itself is not offered to it as a picture
QString Native::picture() const
{
    const QMimeData *m = QGuiApplication::clipboard()->mimeData();
    return m ? QString::fromLatin1(m->data(QStringLiteral("image/png")).toBase64()) : QString();
}

QString Native::drawing() const
{
    const QMimeData *m = QGuiApplication::clipboard()->mimeData();
    return m ? QString::fromUtf8(m->data(Svg)) : QString();
}

Office *Native::first() const
{
    QQmlEngine *e = qmlEngine(this);
    return e ? e->rootContext()->contextProperty(QStringLiteral("office")).value<Office *>() : nullptr;
}

Office *Native::another()
{
    auto *o = new Office(studioKeys(), this);
    // (what it answers with is called there)
    if (QQmlEngine *e = qmlEngine(this))
        QQmlEngine::setContextForObject(o, e->rootContext());
    QQmlEngine::setObjectOwnership(o, QQmlEngine::CppOwnership);
    return o;
}

void Native::drop(Office *o)
{
    if (o && o->parent() == this)
        o->deleteLater();
}

QString Native::keyName(int key, int mods) const
{
    if (key == Qt::Key_Control || key == Qt::Key_Shift || key == Qt::Key_Alt || key == Qt::Key_Meta || key == Qt::Key_AltGr || key == 0 || key == Qt::Key_unknown)
        return {};
    const auto held = Qt::KeyboardModifiers(mods) & (Qt::ControlModifier | Qt::ShiftModifier | Qt::AltModifier);
    return QKeySequence(QKeyCombination(held, Qt::Key(key))).toString(QKeySequence::PortableText);
}

void Native::setWindow(QQuickWindow *w)
{
    if (m_window == w)
        return;
    if (m_window)
        m_window->removeEventFilter(this);
    m_window = w;
    if (w)
        w->installEventFilter(this);
    emit windowChanged();
}

bool Native::eventFilter(QObject *, QEvent *e)
{
    if (e->type() == QEvent::TabletMove || e->type() == QEvent::TabletPress) {
        const auto *t = static_cast<QTabletEvent *>(e);
        const QPointF now(t->xTilt(), t->yTilt());
        if (now != m_tilt) {
            m_tilt = now;
            emit tiltChanged();
        }
    }
    return false;
}

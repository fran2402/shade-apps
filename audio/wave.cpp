#include "wave.h"

#include <QQuickWindow>
#include <QSGFlatColorMaterial>
#include <QSGGeometryNode>
#include <QtEndian>
#include <algorithm>
#include <cmath>

Wave::Wave(QQuickItem *parent) : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    connect(this, &Wave::askedChanged, this, &Wave::again);
    connect(this, &Wave::shapeChanged, this, [this] { look(); update(); });
}

Wave::~Wave()
{
    forget();
}

void Wave::forget()
{
    if (m_told) {
        if (!m_key.isEmpty())
            m_told->unwatch(m_key);
        for (const QString &k : std::as_const(m_keys))
            m_told->unwatch(k);
    }
    m_key.clear();
    m_keys.clear();
    m_tiles.clear();
    m_whole = {};
    m_block = 0;
}

void Wave::componentComplete()
{
    QQuickItem::componentComplete();
    again();
}

void Wave::geometryChange(const QRectF &now, const QRectF &was)
{
    QQuickItem::geometryChange(now, was);
    if (now.size() != was.size()) {
        look();
        update();
    }
}

qreal Wave::ratio() const
{
    return std::max<qreal>(1, window() ? window()->effectiveDevicePixelRatio() : 1);
}

void Wave::again()
{
    if (!isComponentComplete())
        return;
    const QString key = !m_live.isEmpty() || m_source <= 0 ? QString() : QStringLiteral("wave/%1/%2/%3").arg(m_epoch).arg(m_source).arg(m_channel);
    if (m_told == m_office && key == m_key && m_live.isEmpty())
        return;
    // (what is asked for now comes before what is let go: the same picture isn't drawn twice)
    const QString first = m_office && !key.isEmpty() ? key : QString();
    if (!first.isEmpty())
        m_office->watch(first, {{QStringLiteral("draw"), QStringLiteral("wave")}, {QStringLiteral("source"), m_source}, {QStringLiteral("ch"), m_channel}});
    forget();
    if (m_told != m_office) {
        disconnect(m_heard);
        m_heard = {};
        m_told = m_office;
        if (m_office)
            m_heard = connect(m_office, &Office::pictureChanged, this, [this](const QString &k) {
                if (k == m_key || (!m_live.isEmpty() && k == m_live))
                    m_whole = m_office->picture(k);
                else if (const int t = m_keys.key(k, -1); t >= 0)
                    m_tiles[t] = m_office->picture(k);
                else
                    return;
                update();
            });
    }
    m_key = first;
    if (m_office)
        m_whole = m_office->picture(m_live.isEmpty() ? m_key : m_live);
    look();
    update();
}

void Wave::look()
{
    if (!isComponentComplete() || !m_office || m_key.isEmpty() || width() <= 0)
        return;
    const qreal each = m_span / (width() * ratio());        // samples in a pixel
    const int block = each >= 256 ? 0 : each >= 64 ? 64 : each >= 8 ? 8 : 1;
    QMap<int, QString> keys;
    if (block) {
        const qreal wide = qreal(Tile) * block;
        const int a = int(std::max<qreal>(0, m_from) / wide), b = int(std::max<qreal>(0, m_from + m_span) / wide);
        for (int t = a; t <= b && t < a + 16; ++t)
            keys.insert(t, QStringLiteral("fine/%1/%2/%3/%4/%5").arg(m_epoch).arg(m_source).arg(m_channel).arg(block).arg(t));
    }
    if (block == m_block && keys == m_keys)
        return;
    const auto was = std::exchange(m_keys, keys);
    m_tiles.clear();
    m_block = block;
    for (auto i = keys.cbegin(); i != keys.cend(); ++i) {
        if (const QImage had = m_office->picture(i.value()); !had.isNull())
            m_tiles.insert(i.key(), had);
        if (was.value(i.key()) != i.value())
            m_office->watch(i.value(), {{QStringLiteral("draw"), QStringLiteral("fine")}, {QStringLiteral("source"), m_source}, {QStringLiteral("ch"), m_channel}, {QStringLiteral("block"), block}, {QStringLiteral("tile"), i.key()}});
    }
    for (auto i = was.cbegin(); i != was.cend(); ++i)
        if (keys.value(i.key()) != i.value())
            m_office->unwatch(i.value());
}

static bool pair(const QImage &m, qint64 i, int &lo, int &hi)
{
    if (m.isNull() || i < 0 || i >= qint64(m.width()) * m.height())
        return false;
    const auto *p = reinterpret_cast<const qint16 *>(m.constScanLine(int(i / m.width()))) + (i % m.width()) * 2;
    lo = std::min<int>(lo, qFromLittleEndian(p[0]));
    hi = std::max<int>(hi, qFromLittleEndian(p[1]));
    return true;
}

// the node: the shape, and under it, where they stand apart, the samples as dots
QSGNode *Wave::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *n = static_cast<QSGGeometryNode *>(old);
    const qreal px = 1 / ratio(), h = height(), mid = h / 2;
    const int cols = int(std::min<qreal>(16384, std::ceil(width() / px)));
    if ((m_whole.isNull() && m_tiles.isEmpty()) || cols < 1 || h <= 0 || m_span <= 0) {
        delete n;
        return nullptr;
    }
    const auto make = [this] {
        auto *g = new QSGGeometryNode;
        g->setMaterial(new QSGFlatColorMaterial);
        g->setFlags(QSGNode::OwnsMaterial | QSGNode::OwnsGeometry);
        g->setGeometry(new QSGGeometry(QSGGeometry::defaultAttributes_Point2D(), 0));
        return g;
    };
    if (!n) {
        n = make();
        auto *dots = make();
        dots->setFlag(QSGNode::OwnedByParent);
        dots->geometry()->setDrawingMode(QSGGeometry::DrawTriangles);
        n->appendChildNode(dots);
    }
    auto *dots = static_cast<QSGGeometryNode *>(n->firstChild());
    for (auto *g : {n, dots})
        static_cast<QSGFlatColorMaterial *>(g->material())->setColor(m_color);

    std::vector<std::pair<qreal, qreal>> env;
    for (const QVariant &v : m_envelope)
        if (const auto p = v.toList(); p.size() == 2)
            env.push_back({p[0].toReal(), p[1].toReal()});
    size_t e = 0;
    const auto gainAt = [&](qreal x) {      // x grows from call to call
        if (env.empty())
            return m_gain;
        while (e + 1 < env.size() && env[e + 1].first <= x)
            ++e;
        qreal db = env[e].second;
        if (x > env[e].first && e + 1 < env.size() && env[e + 1].first > env[e].first)
            db += (env[e + 1].second - db) * (x - env[e].first) / (env[e + 1].first - env[e].first);
        return m_gain * std::pow(10, db / 20);
    };
    const auto y = [&](qreal v) { return float(mid - std::clamp<qreal>(v, -1, 1) * mid); };
    const qreal each = m_span / (width() / px);
    dots->geometry()->allocate(0);

    if (m_block == 1 && each < 0.5) {
        // the samples themselves, joined by a line of its own thickness
        const qint64 a = qint64(std::floor(m_from)), b = qint64(std::ceil(m_from + m_span));
        std::vector<QPointF> pts;
        for (qint64 i = a; i <= b; ++i) {
            int lo = 32767, hi = -32768;
            if (i < 0 || !pair(m_tiles.value(int(i / Tile)), i % Tile, lo, hi))
                continue;
            const qreal x = (qreal(i) - m_from) / m_span;
            pts.push_back({x * width(), qreal(y(hi / 32767.0 * gainAt(x)))});
        }
        const qreal half = std::max(px * 0.75, qreal(0.6));
        auto *g = n->geometry();
        g->setDrawingMode(QSGGeometry::DrawTriangleStrip);
        g->allocate(int(pts.size()) * 2);
        auto *v = g->vertexDataAsPoint2D();
        for (size_t i = 0; i < pts.size(); ++i) {
            const QPointF d = pts[std::min(i + 1, pts.size() - 1)] - pts[i ? i - 1 : 0];
            const qreal l = std::max(1e-6, std::hypot(d.x(), d.y()));
            const QPointF o(-d.y() / l * half, d.x() / l * half);
            v[i * 2].set(float(pts[i].x() + o.x()), float(pts[i].y() + o.y()));
            v[i * 2 + 1].set(float(pts[i].x() - o.x()), float(pts[i].y() - o.y()));
        }
        if (1 / each > 6) {
            const float r = float(std::min<qreal>(3, 0.25 / each * px + 1));
            auto *dg = dots->geometry();
            dg->allocate(int(pts.size()) * 6);
            auto *w = dg->vertexDataAsPoint2D();
            for (const QPointF &p : pts) {
                const float x = float(p.x()), q = float(p.y());
                w[0].set(x - r, q); w[1].set(x, q - r); w[2].set(x + r, q);
                w[3].set(x - r, q); w[4].set(x + r, q); w[5].set(x, q + r);
                w += 6;
            }
        }
    } else {
        auto *g = n->geometry();
        g->setDrawingMode(QSGGeometry::DrawTriangleStrip);
        if (g->vertexCount() != cols * 2)
            g->allocate(cols * 2);
        auto *v = g->vertexDataAsPoint2D();
        const float thin = float(px / 2);
        for (int c = 0; c < cols; ++c) {
            const qreal s = m_from + qreal(c) / cols * m_span, t = m_from + qreal(c + 1) / cols * m_span;
            int lo = 32767, hi = -32768;
            bool fine = m_block > 0;
            if (fine) {
                const qint64 a = qint64(std::floor(s / m_block)), b = std::max(a + 1, qint64(std::floor(t / m_block)) + 1);
                for (qint64 i = a; i < b && fine; ++i)
                    if (i >= 0)
                        fine = pair(m_tiles.value(int(i / Tile)), i % Tile, lo, hi);
            }
            if (!fine) {        // not there yet: from the whole
                const qint64 a = qint64(std::floor(s / 256)), b = std::max(a + 1, qint64(std::floor(t / 256)));
                for (qint64 i = std::max<qint64>(0, a); i < b; ++i)
                    pair(m_whole, i, lo, hi);
            }
            if (lo > hi)
                lo = hi = 0;
            const qreal k = gainAt(qreal(c) / cols);
            const float x = float(qreal(c) / cols * width()), up = y(hi / 32767.0 * k), down = y(lo / 32767.0 * k);
            const bool flat = down - up < 2 * thin;
            v[c * 2].set(x, flat ? (up + down) / 2 - thin : up);
            v[c * 2 + 1].set(x, flat ? (up + down) / 2 + thin : down);
        }
    }
    n->markDirty(QSGNode::DirtyGeometry | QSGNode::DirtyMaterial);
    dots->markDirty(QSGNode::DirtyGeometry | QSGNode::DirtyMaterial);
    return n;
}

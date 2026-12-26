#include "wave.h"

#include <QQuickWindow>
#include <QSGFlatColorMaterial>
#include <QSGGeometryNode>
#include <algorithm>
#include <QtEndian>
#include <cmath>

static constexpr qreal PerSecond = 187.5;       // engine/src/pictures.rs, PEAKS

Wave::Wave(QQuickItem *parent) : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    connect(this, &Wave::askedChanged, this, &Wave::again);
    connect(this, &Wave::shapeChanged, this, &QQuickItem::update);
}

Wave::~Wave()
{
    if (m_office && !m_watched.isEmpty())
        m_office->unwatch(m_watched);
}

void Wave::componentComplete()
{
    QQuickItem::componentComplete();
    again();
}

void Wave::geometryChange(const QRectF &now, const QRectF &was)
{
    QQuickItem::geometryChange(now, was);
    if (now.size() != was.size())
        update();
}

void Wave::again()
{
    if (!isComponentComplete())
        return;
    // another engine, or none while nothing of it is seen
    if (m_told != m_office) {
        if (m_told && !m_watched.isEmpty())
            m_told->unwatch(m_watched);
        disconnect(m_heard);
        m_heard = {};
        m_watched.clear();
        m_told = m_office;
    }
    if (!m_office)
        return;
    const QString key = m_item > 0 ? QStringLiteral("peaks/%1/%2").arg(m_item).arg(m_stream) : QString();
    if (key == m_watched)
        return;
    if (!m_heard)
        m_heard = connect(m_office, &Office::pictureChanged, this, [this](const QString &k) {
            if (k != m_watched)
                return;
            m_peaks = m_office->picture(k);
            emit readyChanged();
            update();
        });
    const QString was = std::exchange(m_watched, key);
    if (!key.isEmpty())
        m_office->watch(key, {{QStringLiteral("draw"), QStringLiteral("peaks")}, {QStringLiteral("item"), m_item}, {QStringLiteral("stream"), m_stream}});
    if (!was.isEmpty())
        m_office->unwatch(was);
    m_peaks = key.isEmpty() ? QImage() : m_office->picture(key);
    emit readyChanged();
    update();
}

QSGNode *Wave::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *n = static_cast<QSGGeometryNode *>(old);
    const qreal px = 1 / std::max<qreal>(1, window() ? window()->effectiveDevicePixelRatio() : 1);
    const int cols = int(std::min<qreal>(16384, std::ceil(width() / px)));
    if (m_peaks.isNull() || cols < 1 || height() <= 0) {
        delete n;
        return nullptr;
    }
    if (!n) {
        n = new QSGGeometryNode;
        n->setMaterial(new QSGFlatColorMaterial);
        n->setFlags(QSGNode::OwnsMaterial | QSGNode::OwnsGeometry);
    }
    if (!n->geometry() || n->geometry()->vertexCount() != cols * 2) {
        auto *g = new QSGGeometry(QSGGeometry::defaultAttributes_Point2D(), cols * 2);
        g->setDrawingMode(QSGGeometry::DrawTriangleStrip);
        n->setGeometry(g);
    }
    static_cast<QSGFlatColorMaterial *>(n->material())->setColor(m_color);
    auto *v = n->geometry()->vertexDataAsPoint2D();
    const int row = m_peaks.width(), total = row * m_peaks.height();
    const auto at = [&](int i) { return reinterpret_cast<const qint16 *>(m_peaks.constScanLine(i / row)) + (i % row) * 2; };
    const qreal h = height(), mid = m_standing ? h : h / 2, tall = m_standing ? h : h / 2, thin = px / 2;
    for (int c = 0; c < cols; ++c) {
        qreal a = qreal(c) / cols, b = qreal(c + 1) / cols;
        if (m_backwards) {
            a = 1 - a;
            b = 1 - b;
            std::swap(a, b);
        }
        const int first = int((m_from + a * m_span) * PerSecond), last = std::max(first + 1, int((m_from + b * m_span) * PerSecond));
        int lo = 0, hi = 0;
        for (int i = std::max(0, first); i < std::min(total, last); ++i) {
            const qint16 *p = at(i);
            lo = std::min<int>(lo, qFromLittleEndian(p[0]));
            hi = std::max<int>(hi, qFromLittleEndian(p[1]));
        }
        const qreal up = std::min<qreal>(1, (m_standing ? std::max(hi, -lo) : hi) / 32767.0 * m_gain), down = m_standing ? 0 : std::min<qreal>(1, -lo / 32767.0 * m_gain);
        const float x = float(qreal(c) / cols * width());
        v[c * 2].set(x, float(mid - std::max(thin, up * tall)));
        v[c * 2 + 1].set(x, float(mid + (m_standing ? 0 : std::max(thin, down * tall))));
    }
    n->markDirty(QSGNode::DirtyGeometry | QSGNode::DirtyMaterial);
    return n;
}

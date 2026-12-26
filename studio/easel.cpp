#include "easel.h"

#include <QJsonArray>
#include <QPainter>
#include <QQuickWindow>
#include <QSGImageNode>
#include <algorithm>
#include <cmath>

// ── the picture

Easel::Easel(QQuickItem *parent) : View(parent)
{
    setFlag(ItemHasContents);
    connect(this, &View::viewChanged, this, &Easel::ask);
    connect(this, &Easel::phaseChanged, this, &QQuickItem::update);
}

Easel::~Easel()
{
    if (m_heard)
        letGo(m_heard);
}

void Easel::letGo(Office *o)
{
    for (QString *k : {&m_showing, &m_wanted})
        if (!k->isEmpty())
            o->unwatch(std::exchange(*k, {}));
}

void Easel::componentComplete()
{
    QQuickItem::componentComplete();
    ask();
}

void Easel::geometryChange(const QRectF &now, const QRectF &was)
{
    QQuickItem::geometryChange(now, was);
    ask();
}

void Easel::itemChange(ItemChange change, const ItemChangeData &data)
{
    QQuickItem::itemChange(change, data);
    if (change == ItemVisibleHasChanged && !data.boolValue && m_what != QLatin1String("canvas") && m_heard) {
        // out of sight nothing is drawn for it
        letGo(m_heard);
        m_stale = false;
    }
    if (change == ItemDevicePixelRatioHasChanged || change == ItemSceneChange || change == ItemVisibleHasChanged)
        ask();
}

// one at a time: the newest view is asked for once the one before it is there
void Easel::ask()
{
    update();
    if (isComponentComplete() && m_heard != m_office) {
        // another document: nothing of the one before is shown
        if (m_heard) {
            m_heard->disconnect(this);
            letGo(m_heard);
        }
        m_heard = m_office;
        m_stale = false;
        m_image = {};
        m_grounds.clear();
        emit groundsChanged();
        if (m_office)
            connect(m_office, &Office::pictureChanged, this, &Easel::arrived);
        emit readyChanged();
    }
    if (!isComponentComplete() || !m_office || !isVisible() || !window() || width() < 1 || height() < 1 || m_zoom <= 0)
        return;
    if (!m_wanted.isEmpty()) {
        m_stale = true;
        return;
    }
    const Look &have = m_shown;
    const qreal dpr = window()->effectiveDevicePixelRatio();
    // close up from whole screen pixels on: moving it, the engine keeps what it has drawn
    QPointF at = m_origin - m_corner;
    if (const qreal k = m_zoom * dpr; k > 1)
        at = {std::round(at.x() * k) / k, std::round(at.y() * k) / k};
    if (!m_showing.isEmpty() && have.origin == at && have.zoom == m_zoom && have.size == size())
        return;
    m_asked = {at, m_zoom, size()};
    m_wanted = m_what + QLatin1Char(':') + QString::number(++m_serial);
    m_office->watch(m_wanted, {{QStringLiteral("x"), at.x()}, {QStringLiteral("y"), at.y()}, {QStringLiteral("c"), QVariantList{0, 0}}, {QStringLiteral("scale"), m_zoom * dpr},
                               {QStringLiteral("ratio"), dpr}, {QStringLiteral("w"), int(std::ceil(width() * dpr))}, {QStringLiteral("h"), int(std::ceil(height() * dpr))}});
}

void Easel::arrived(const QString &key)
{
    if (key != m_wanted && key != m_showing)
        return;
    const bool first = m_image.isNull();
    QImage got = m_office->picture(key);
    if (m_what == QLatin1String("ants") && got.width() > 1) {
        // the outline once per phase, under each other: black and white stripes a step further each time
        QImage all(got.width(), got.height() * Phases, QImage::Format_RGBA8888_Premultiplied);
        all.fill(Qt::transparent);
        for (int y = 0; y < got.height(); ++y) {
            const auto *from = reinterpret_cast<const quint32 *>(got.constScanLine(y));
            for (int x = 0; x < got.width(); ++x) {
                if (!from[x])
                    continue;
                for (int f = 0; f < Phases; ++f) {
                    const bool light = ((x + y + f) % Phases) < Phases / 2;
                    reinterpret_cast<quint32 *>(all.scanLine(y + f * got.height()))[x] = light ? 0xffffffffu : 0xff000000u;
                }
            }
        }
        got = all;
    }
    m_image = got;
    m_fresh = true;
    const bool newest = key == m_wanted;
    if (newest) {
        if (!m_showing.isEmpty())
            m_office->unwatch(m_showing);
        m_showing = std::exchange(m_wanted, {});
        m_shown = m_asked;
        lookAtPapers();
        if (std::exchange(m_stale, false))
            ask();
    }
    if (!newest)
        lookAtPapers();
    update();
    if (first)
        emit readyChanged();
}

// whether anything shines through a paper, as far as it is in the picture, and what color it has
void Easel::lookAtPapers()
{
    if (m_papers.isEmpty() || m_image.width() <= 1 || m_shown.zoom <= 0)
        return;
    const qreal k = m_shown.zoom * window()->effectiveDevicePixelRatio();
    QVariantList now;
    for (int i = 0; i < m_papers.size(); ++i) {
        const QVariantList r = m_papers[i].toList();
        const QPointF at = (QPointF(r.value(0).toReal(), r.value(1).toReal()) - m_shown.origin - m_corner) * k;
        // (not its edge, which is only partly there)
        const QRect in = QRectF(at, QSizeF(r.value(2).toReal(), r.value(3).toReal()) * k).toAlignedRect().adjusted(2, 2, -2, -2) & m_image.rect();
        if (in.isEmpty()) {
            now << m_grounds.value(i);
            continue;
        }
        bool open = false;
        for (int y = in.top(); y <= in.bottom() && !open; ++y) {
            const auto *line = reinterpret_cast<const quint32 *>(m_image.constScanLine(y));
            open = !std::all_of(line + in.left(), line + in.right() + 1, [](quint32 c) { return c >= 0xff000000u; });
        }
        now << (open ? QString() : m_image.pixelColor(in.topLeft()).name());
    }
    if (now != m_grounds) {
        m_grounds = now;
        emit groundsChanged();
    }
}

QSGNode *Easel::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *n = static_cast<QSGImageNode *>(old);
    if (m_image.width() <= 1 || m_shown.zoom <= 0) {
        delete n;
        return nullptr;
    }
    if (!n) {
        n = window()->createImageNode();
        n->setOwnsTexture(true);
        m_fresh = true;
    }
    if (std::exchange(m_fresh, false))
        n->setTexture(window()->createTextureFromImage(m_image));
    const qreal k = m_zoom / m_shown.zoom;
    const bool still = qFuzzyCompare(k, 1.0);
    n->setFiltering(still ? QSGTexture::Nearest : QSGTexture::Linear);
    const int rows = m_what == QLatin1String("ants") ? Phases : 1;
    const qreal h = n->texture()->textureSize().height() / qreal(rows);
    n->setSourceRect(QRectF(0, h * (m_phase % rows), n->texture()->textureSize().width(), h));
    // (its own size: the item's, rounded up to whole pixels)
    const qreal dpr = window()->effectiveDevicePixelRatio();
    QPointF at = (m_shown.origin - m_origin + m_corner) * m_zoom;
    if (still)
        at = {std::round(at.x() * dpr) / dpr, std::round(at.y() * dpr) / dpr};
    n->setRect(QRectF(at, QSizeF(n->texture()->textureSize().width(), h) / dpr * k));
    return n;
}

// ── what lies over it

Marks::Marks(QQuickItem *parent) : QQuickPaintedItem(parent)
{
    connect(this, &Marks::lookChanged, this, [this] {
        if (m_office && m_heard != m_office) {
            if (m_heard)
                m_heard->disconnect(this);
            m_heard = m_office;
            connect(m_office, &Office::rawChanged, this, &Marks::read);
        }
        read();
    });
}

void Marks::read()
{
    if (m_office)
        m_what = m_office->raw(QStringLiteral("window"));
    QRectF caret;
    for (const QJsonValue l : m_what[QLatin1String("marks")][QLatin1String("lines")].toArray())
        if (l[QLatin1String("kind")].toString() == QLatin1String("caret"))
            caret = path(l[QLatin1String("d")].toString()).boundingRect();
    if (caret != m_caret) {
        m_caret = caret;
        emit caretChanged();
    }
    QRectF chosen;
    if (const QJsonArray f = m_what[QLatin1String("marks")][QLatin1String("frame")].toArray(); f.size() == 4) {
        QPolygonF c;
        for (const QJsonValue p : f)
            c << QPointF(p[0].toDouble(), p[1].toDouble());
        chosen = c.boundingRect();
    } else if (const QJsonArray b = m_what[QLatin1String("frame")].toArray(); b.size() == 4) {
        chosen = QRectF(QPointF(b[0].toDouble(), b[1].toDouble()), QPointF(b[2].toDouble(), b[3].toDouble()));
    }
    if (chosen != m_chosen) {
        m_chosen = chosen;
        emit chosenChanged();
    }
    update();
}

QPointF Marks::at(const QJsonValue &v) const { return (QPointF(v[0].toDouble(), v[1].toDouble()) - m_origin) * m_zoom; }

// an outline as the engine writes one: M, L, Q, C and Z, each with its own letter, in canvas places
QPainterPath Marks::path(const QString &svg) const
{
    QPainterPath p;
    double n[6];
    int have = 0;
    QChar what;
    const QChar *c = svg.constData(), *end = c + svg.size();
    while (c < end) {
        if (c->isLetter() && *c != QLatin1Char('e')) {
            what = *c++;
            have = 0;
            if (what == QLatin1Char('Z'))
                p.closeSubpath();
            continue;
        }
        if (*c == QLatin1Char(' ') || *c == QLatin1Char(',')) {
            ++c;
            continue;
        }
        const QChar *from = c;
        for (++c; c < end && (c->isDigit() || *c == QLatin1Char('.') || *c == QLatin1Char('e') || ((*c == QLatin1Char('-') || *c == QLatin1Char('+')) && c[-1] == QLatin1Char('e'))); ++c) { }
        n[have++] = QStringView(from, c - from).toDouble();
        const int need = what == QLatin1Char('C') ? 6 : what == QLatin1Char('Q') ? 4 : what == QLatin1Char('H') || what == QLatin1Char('V') ? 1 : 2;
        if (have < need)
            continue;
        have = 0;
        const auto at = [&](int i) { return (QPointF(n[i], n[i + 1]) - m_origin) * m_zoom; };
        if (what == QLatin1Char('M'))
            p.moveTo(at(0));
        else if (what == QLatin1Char('L'))
            p.lineTo(at(0));
        else if (what == QLatin1Char('Q'))
            p.quadTo(at(0), at(2));
        else if (what == QLatin1Char('C'))
            p.cubicTo(at(0), at(2), at(4));
        else if (what == QLatin1Char('H'))
            p.lineTo((n[0] - m_origin.x()) * m_zoom, p.currentPosition().y());
        else if (what == QLatin1Char('V'))
            p.lineTo(p.currentPosition().x(), (n[0] - m_origin.y()) * m_zoom);
    }
    return p;
}

// a box to pull at: its outline, and a square at each corner and side
void Marks::frame(QPainter &p, const QPolygonF &c) const
{
    p.setBrush(Qt::NoBrush);
    p.setPen(QPen(edge(), 3 * m_unit));
    p.drawPolygon(c);
    p.setPen(QPen(m_accent, 1.5 * m_unit));
    p.drawPolygon(c);
    const qreal r = 3.5 * m_unit;
    p.setBrush(m_ink);
    const bool wide = QLineF(c[0], c[1]).length() > 40 * m_unit, high = QLineF(c[1], c[2]).length() > 40 * m_unit;
    for (int i = 0; i < 4; ++i) {
        const QPointF a = c[i], b = c[(i + 1) % 4];
        p.save();
        p.translate(a);
        p.rotate(-QLineF(c[0], c[1]).angle());
        p.drawRoundedRect(QRectF(-r, -r, 2 * r, 2 * r), m_unit, m_unit);
        p.restore();
        if (i % 2 ? high : wide) {
            p.save();
            p.translate((a + b) / 2);
            p.rotate(-QLineF(c[0], c[1]).angle());
            p.drawRoundedRect(QRectF(-r, -r, 2 * r, 2 * r), m_unit, m_unit);
            p.restore();
        }
    }
}

// under what has the theme's color, which may be as light as the picture
QColor Marks::edge() { return QColor(0, 0, 0, 110); }

// how far it is from one thing to the next, an end stroke at each
void Marks::gap(QPainter &p, const QPointF &a, const QPointF &b) const
{
    const QLineF l(a, b);
    if (l.length() < 1)
        return;
    const QPointF side = QPointF(-l.dy(), l.dx()) / l.length() * 4 * m_unit;
    p.setPen(QPen(m_guide, m_unit));
    p.drawLine(l);
    p.drawLine(a - side, a + side);
    p.drawLine(b - side, b + side);
}

void Marks::paint(QPainter *painter)
{
    QPainter &p = *painter;
    p.setRenderHint(QPainter::Antialiasing);
    const QJsonObject marks = m_what[QLatin1String("marks")].toObject(), sketch = m_what[QLatin1String("sketch")].toObject();
    QColor soft = m_accent;
    soft.setAlphaF(0.22f);
    // a light line with a dark one under it is seen on everything
    const auto contrast = [&](const QPainterPath &d, Qt::PenStyle style = Qt::SolidLine) {
        p.strokePath(d, QPen(QColor(0, 0, 0, 150), 3 * m_unit, style, Qt::RoundCap, Qt::RoundJoin));
        p.strokePath(d, QPen(Qt::white, 1.25 * m_unit, style, Qt::RoundCap, Qt::RoundJoin));
    };

    for (const QJsonValue f : marks[QLatin1String("fills")].toArray()) {
        const QPainterPath d = path(f[QLatin1String("d")].toString());
        p.fillPath(d, soft);
        if (f[QLatin1String("kind")].toString() == QLatin1String("marquee"))
            p.strokePath(d, QPen(m_accent, m_unit));
    }
    for (const QJsonValue l : marks[QLatin1String("lines")].toArray()) {
        const QPainterPath d = path(l[QLatin1String("d")].toString());
        const QString kind = l[QLatin1String("kind")].toString();
        if (kind == QLatin1String("caret")) {
            contrast(d);
            continue;
        }
        if (kind == QLatin1String("net")) {
            // (the perspective grid, in the colour of its side)
            p.strokePath(d, QPen(QColor(l[QLatin1String("color")].toString()), m_unit));
            continue;
        }
        // (what the others are aligned to stands out)
        const bool guide = kind == QLatin1String("guide");
        QPen pen(guide ? m_guide : m_accent, (kind == QLatin1String("key") ? 3.5 : guide || kind == QLatin1String("handle") ? 1 : 1.5) * m_unit);
        if (l[QLatin1String("dash")].toBool())
            pen.setDashPattern({4, 3});
        else if (!guide)
            p.strokePath(d, QPen(edge(), pen.widthF() + 1.25 * m_unit));
        p.strokePath(d, pen);
    }
    const QJsonArray corners = marks[QLatin1String("frame")].toArray();
    if (corners.size() == 4)
        frame(p, {at(corners[0]), at(corners[1]), at(corners[2]), at(corners[3])});
    const QJsonArray box = m_what[QLatin1String("frame")].toArray();
    if (box.size() == 4) {
        const QRectF r((QPointF(box[0].toDouble(), box[1].toDouble()) - m_origin) * m_zoom, (QPointF(box[2].toDouble(), box[3].toDouble()) - m_origin) * m_zoom);
        frame(p, {r.topLeft(), r.topRight(), r.bottomRight(), r.bottomLeft()});
    }
    for (const QJsonValue d : marks[QLatin1String("dots")].toArray()) {
        const QPointF c = at(d[QLatin1String("at")]);
        const bool on = d[QLatin1String("on")].toBool(), round = d[QLatin1String("round")].toBool();
        const qreal r = (round ? 3 : 3.5) * m_unit;
        const QString own = d[QLatin1String("color")].toString();
        p.setPen(QPen(on && !round ? m_ink : m_accent, 1.5 * m_unit));
        p.setBrush(!own.isEmpty() ? QColor(own) : on ? m_accent : m_ink);
        const QRectF b(c.x() - r, c.y() - r, 2 * r, 2 * r);
        if (round)
            p.drawEllipse(b);
        else
            p.drawRect(b);
    }

    // the handles a shape has of its own: a target for round corners, a diamond for the number of sides
    for (const QJsonValue w : marks[QLatin1String("widgets")].toArray()) {
        const QPointF c = at(w[QLatin1String("at")]);
        const QString form = w[QLatin1String("form")].toString();
        const bool on = w[QLatin1String("on")].toBool();
        const auto shape = [&](qreal r) {
            if (form == QLatin1String("sides"))
                p.drawPolygon(QPolygonF{c - QPointF(0, r), c + QPointF(r, 0), c + QPointF(0, r), c - QPointF(r, 0)});
            else
                p.drawEllipse(c, r, r);
        };
        p.setPen(Qt::NoPen);
        p.setBrush(edge());
        shape(6.75 * m_unit);
        p.setPen(QPen(m_accent, 1.5 * m_unit));
        p.setBrush(m_ink);
        shape(5 * m_unit);
        if (form == QLatin1String("sides"))
            continue;
        if (form == QLatin1String("corner") || on) {
            p.setPen(Qt::NoPen);
            p.setBrush(m_accent);
            p.drawEllipse(c, 2 * m_unit, 2 * m_unit);
        }
    }

    // what is being dragged out
    const QJsonArray m = sketch[QLatin1String("marquee")].toArray();
    if (m.size() == 4) {
        const QRectF r((QPointF(m[0].toDouble(), m[1].toDouble()) - m_origin) * m_zoom, QSizeF(m[2].toDouble(), m[3].toDouble()) * m_zoom);
        QPainterPath d;
        if (sketch[QLatin1String("round")].toBool())
            d.addEllipse(r);
        else
            d.addRect(r);
        contrast(d);
    }
    const auto through = [&](const QJsonArray &points) {
        QPainterPath d;
        for (int i = 0; i < points.size(); ++i)
            i ? d.lineTo(at(points[i])) : d.moveTo(at(points[i]));
        return d;
    };
    if (const QJsonArray l = sketch[QLatin1String("line")].toArray(); l.size() > 1)
        contrast(through(l));
    if (const QJsonArray t = sketch[QLatin1String("trail")].toArray(); !t.isEmpty()) {
        QPainterPath d = through(t);
        if (t.size() == 1)
            d.lineTo(at(t[0]) + QPointF(0.01, 0));
        QColor c = m_accent;
        c.setAlphaF(0.45f);
        p.strokePath(d, QPen(c, std::max(2.0, m_trail * m_zoom), Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
    }
    if (const QJsonArray s = sketch[QLatin1String("span")].toArray(); s.size() == 2) {
        const QPointF a = at(s[0]), b = at(s[1]);
        QPainterPath d(a);
        d.lineTo(b);
        contrast(d);
        p.setPen(QPen(m_accent, 1.5 * m_unit));
        p.setBrush(m_ink);
        for (const QPointF &c : {a, b})
            p.drawEllipse(c, 4 * m_unit, 4 * m_unit);
    }
    if (const QJsonValue s = sketch[QLatin1String("source")]; s.isArray()) {
        const QPointF c = at(s);
        const qreal r = 7 * m_unit;
        QPainterPath d;
        d.moveTo(c - QPointF(r, 0));
        d.lineTo(c + QPointF(r, 0));
        d.moveTo(c - QPointF(0, r));
        d.lineTo(c + QPointF(0, r));
        contrast(d);
    }

    // where it is in line with something, and how wide the gaps are
    struct Note { QPointF at; QString text; bool guide = false, middle = false; };
    QList<Note> notes;
    for (const QJsonValue g : sketch[QLatin1String("guides")].toArray()) {
        const QPointF a = at(g[QLatin1String("a")]), b = at(g[QLatin1String("b")]);
        if (const QString text = g[QLatin1String("text")].toString(); !text.isEmpty()) {
            gap(p, a, b);
            notes << Note{(a + b) / 2, text, true, true};
        } else {
            p.setPen(QPen(m_guide, m_unit));
            p.drawLine(a, b);
        }
    }
    for (const QJsonValue g : marks[QLatin1String("gaps")].toArray()) {
        const QPointF a = at(g[QLatin1String("a")]), b = at(g[QLatin1String("b")]);
        gap(p, a, b);
        notes << Note{(a + b) / 2, g[QLatin1String("text")].toString(), true, true};
    }
    for (const QJsonValue n : marks[QLatin1String("notes")].toArray())
        notes << Note{at(n[QLatin1String("at")]), n[QLatin1String("text")].toString(), n[QLatin1String("kind")].toString() == QLatin1String("guide")};
    if (const QJsonValue n = sketch[QLatin1String("note")]; n.isObject())
        notes << Note{at(n[QLatin1String("at")]), n[QLatin1String("text")].toString()};

    // what is measured, on chips like a tip's: as large as their lines, in sight, and not on each other
    p.setFont(m_font);
    const QFontMetricsF fm(m_font);
    const QRectF all = boundingRect().adjusted(4 * m_unit, 4 * m_unit, -4 * m_unit, -4 * m_unit);
    QList<QRectF> taken;
    for (const Note &n : std::as_const(notes)) {
        const QSizeF room = fm.size(0, n.text);
        const qreal padX = (n.guide ? 4 : 8) * m_unit, padY = (n.guide ? 1 : 5) * m_unit;
        QRectF b(n.at, QSizeF(std::ceil(room.width()), std::ceil(room.height())) + QSizeF(2 * padX, 2 * padY));
        if (n.middle)
            b.moveCenter(n.at);
        else
            b.translate(QPointF(14, 14) * m_unit);
        b.moveLeft(std::max(all.left(), std::min(b.left(), all.right() - b.width())));
        b.moveTop(std::max(all.top(), std::min(b.top(), all.bottom() - b.height())));
        for (const QRectF &t : std::as_const(taken))
            if (!n.middle && b.intersects(t))
                b.moveTop(t.bottom() + 3 * m_unit);
        taken << b;
        p.setPen(Qt::NoPen);
        p.setBrush(n.guide ? m_guide : QColor(30, 33, 39, 235));
        p.drawRoundedRect(b, 4 * m_unit, 4 * m_unit);
        p.setPen(n.guide ? m_guideInk : QColor(Qt::white));
        p.drawText(b.adjusted(padX, padY, -padX, -padY), Qt::AlignLeft | Qt::AlignVCenter, n.text);
    }
}

// ── rulers

void Ruler::paint(QPainter *painter)
{
    QPainter &p = *painter;
    const qreal long_ = m_upright ? height() : width(), thick = m_upright ? width() : height();
    const qreal k = m_per * m_zoom;         // one of its units on the screen
    if (k <= 0 || long_ < 1)
        return;
    const auto line = [&](qreal at, qreal from) {
        at = std::floor(at) + 0.5;
        m_upright ? p.drawLine(QPointF(from, at), QPointF(thick, at)) : p.drawLine(QPointF(at, from), QPointF(at, thick));
    };
    if (m_span.size() == 2) {
        QColor soft = m_accent;
        soft.setAlphaF(0.3f);
        const qreal a = (m_span[0] - m_start) * m_zoom, b = (m_span[1] - m_start) * m_zoom;
        p.fillRect(m_upright ? QRectF(0, a, thick, b - a) : QRectF(a, 0, b - a, thick), soft);
    }
    qreal step = std::pow(10, std::floor(std::log10(60 * m_unit / k)));
    int parts = 10;
    for (const int by : {1, 2, 5, 10}) {
        if (step * by * k >= 60 * m_unit) {
            step *= by;
            parts = by == 2 ? 4 : by == 5 ? 5 : 10;
            break;
        }
    }
    while (parts > 1 && step * k / parts < 5 * m_unit)
        parts = parts > 5 ? 5 : 1;
    p.setFont(m_font);
    const QFontMetricsF fm(m_font);
    const qreal first = std::floor(m_start / m_per / step);
    for (qreal i = first * parts; ; ++i) {
        const qreal value = i * step / parts, at = value * k - m_start * m_zoom;
        if (at > long_)
            break;
        const bool whole = std::fmod(i, parts) == 0, half = parts % 2 == 0 && std::fmod(i, parts / 2) == 0;
        p.setPen(QPen(m_tick, 1));
        line(at, whole ? 0 : thick * (half ? 0.55 : 0.75));
        if (!whole)
            continue;
        p.setPen(m_ink);
        const QString text = QString::number(value, 'g', 7);
        if (m_upright) {
            // (read from the bottom up, as in other programs)
            p.save();
            p.translate(fm.ascent() + m_unit, at + fm.horizontalAdvance(text) + 3 * m_unit);
            p.rotate(-90);
            p.drawText(QPointF(0, 0), text);
            p.restore();
        } else {
            p.drawText(QPointF(at + 3 * m_unit, fm.ascent() + m_unit), text);
        }
    }
}

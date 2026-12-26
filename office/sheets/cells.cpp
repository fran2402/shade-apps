#include "cells.h"

#include <QJsonArray>
#include <QPainter>
#include <QPainterPath>
#include <algorithm>
#include <cmath>

static quint64 key(int r, int c) { return quint64(r) << 32 | quint32(c); }

static QString letters(int c)
{
    QString s;
    for (++c; c > 0; c = (c - 1) / 26)
        s.prepend(QChar(u'A' + (c - 1) % 26));
    return s;
}

static double luminance(const QColor &c)
{
    auto f = [](double v) { return v <= 0.03928 ? v / 12.92 : std::pow((v + 0.055) / 1.055, 2.4); };
    return 0.2126 * f(c.redF()) + 0.7152 * f(c.greenF()) + 0.0722 * f(c.blueF());
}

static double contrast(const QColor &a, const QColor &b)
{
    const double x = luminance(a), y = luminance(b);
    return (std::max(x, y) + 0.05) / (std::min(x, y) + 0.05);
}

// the color itself where it can be read, else the nearest lighter or darker one of its hue that can
QColor Cells::readable(QColor c, const QColor &ground, const QColor &ink)
{
    if (!c.isValid())
        return ground.isValid() ? (contrast(Qt::black, ground) > contrast(Qt::white, ground) ? QColor(0x1f, 0x1f, 0x1b) : QColor(Qt::white)) : ink;
    // behind glass it is dark, about like this
    const QColor behind = ground.isValid() ? ground : QColor(24, 26, 24);
    const bool up = luminance(behind) < 0.2;
    for (int i = 0; i < 24 && contrast(c, behind) < 4.5; ++i) {
        float h, s, l;
        c.getHslF(&h, &s, &l);
        c.setHslF(h < 0 ? 0 : h, s, std::clamp(l + (up ? 0.035f : -0.035f), 0.f, 1.f));
    }
    return c;
}

// Fills are chosen for white paper. On dark glass the same hue is a deep one: a pale band stays a
// quiet band, and white letters on a strong color stay white. The file keeps what it says.
QColor Cells::shade(QColor c)
{
    float h, s, l;
    c.getHslF(&h, &s, &l);
    if (l <= 0.3f)
        return c;
    c.setHslF(h < 0 ? 0 : h, s * 0.6f, 0.3f - 0.13f * (l - 0.3f) / 0.7f);
    return c;
}

Cells::Cells(QQuickItem *parent) : QQuickPaintedItem(parent)
{
    connect(this, &Cells::changed, this, [this] {
        if (m_office && !m_office->property("cells").toBool()) {
            m_office->setProperty("cells", true);
            connect(m_office, &Office::rawChanged, this, [this] { read(); });
            read();
        }
        update();
    });
}

double Cells::headH() const { return m_heads ? std::round(20 * m_zoom) : 0; }
double Cells::headW() const
{
    if (!m_heads)
        return 0;
    const int last = m_rows.isEmpty() ? 99 : m_rows.last().i + 1;
    return std::round((14 + 8.2 * std::max<int>(2, QString::number(last).size())) * m_zoom);
}

void Cells::read()
{
    const QJsonObject w = m_office->raw(QStringLiteral("window"));
    auto lines = [](const QJsonArray &a, QList<Line> &l, QHash<int, Line> &by) {
        l.clear();
        by.clear();
        for (const QJsonValue &v : a) {
            const Line one{v[0].toInt(), v[1].toDouble(), v[2].toDouble()};
            l.append(one);
            by.insert(one.i, one);
        }
    };
    lines(w[u"rows"].toArray(), m_rows, m_row);
    lines(w[u"cols"].toArray(), m_cols, m_col);
    m_right = w[u"right"].toDouble();
    m_bottom = w[u"bottom"].toDouble();
    const QJsonArray f = w[u"freeze"].toArray();
    m_fr = f.at(0).toInt();
    m_fc = f.at(1).toInt();
    m_fy = f.at(2).toDouble();
    m_fx = f.at(3).toDouble();
    m_lines = w[u"lines"].toBool(true);
    m_heads = w[u"headings"].toBool(true);
    m_sparks = w[u"sparks"].toArray();
    m_merges.clear();
    m_merged.clear();
    for (const QJsonValue &v : w[u"merges"].toArray()) {
        const Merge m{v[0].toInt(), v[1].toInt(), v[2].toInt(), v[3].toInt(), QRectF(v[4].toDouble(), v[5].toDouble(), v[6].toDouble(), v[7].toDouble())};
        for (const Line &r : std::as_const(m_rows))
            if (r.i >= m.r0 && r.i <= m.r1)
                for (const Line &c : std::as_const(m_cols))
                    if (c.i >= m.c0 && c.i <= m.c1)
                        m_merged.insert(key(r.i, c.i), m_merges.size());
        m_merges.append(m);
    }
    m_cells.clear();
    m_at.clear();
    const QJsonArray cells = w[u"cells"].toArray();
    m_cells.reserve(cells.size());
    for (const QJsonValue &v : cells) {
        const QJsonObject o = v.toObject();
        Cell c;
        c.r = o[u"r"].toInt();
        c.c = o[u"c"].toInt();
        c.text = o[u"t"].toString();
        if (o.contains(u"x"))
            c.check = o[u"x"].toBool();
        if (o.contains(u"k"))
            c.ink = QColor(o[u"k"].toString());
        c.number = o[u"n"].toBool();
        c.align = o[u"a"].toInt();
        if (o.contains(u"f")) {
            const QColor f(o[u"f"].toString());
            // white is what a file says for “paper”: here that is the glass
            if (f != QColor(Qt::white))
                c.fill = shade(f);
        }
        const char16_t *edge[4] = {u"bl", u"br", u"bt", u"bb"};
        for (int i = 0; i < 4; ++i)
            c.edges[i] = o[QStringView(edge[i])].toArray();
        if (const QJsonArray b = o[u"bar"].toArray(); b.size() == 2) {
            c.part = b[0].toDouble();
            c.bar = QColor(b[1].toString());
        }
        if (const QJsonArray i = o[u"ic"].toArray(); i.size() == 2) {
            c.icon = i[1].toInt();
            const QString set = i[0].toString();
            c.icons = set.contains(u'5') ? 5 : set.contains(u'4') ? 4 : 3;
        }
        c.spark = o[u"sp"].toInt(-1);
        c.comment = o[u"cm"].toBool();
        c.filter = o[u"fb"].toBool();
        c.bold = o[u"b"].toBool();
        c.italic = o[u"i"].toBool();
        c.underline = o[u"u"].toBool();
        c.strike = o[u"s"].toBool();
        c.wrap = o[u"w"].toBool();
        c.shrink = o[u"sf"].toBool();
        c.link = o[u"l"].toBool();
        c.vs = o[u"vs"].toInt();
        c.size = o[u"z"].toDouble(11);
        c.font = o[u"fn"].toString();
        c.v = o[u"v"].toInt(2);
        c.indent = o[u"in"].toInt();
        c.rotation = o[u"ro"].toInt();
        m_at.insert(key(c.r, c.c), m_cells.size());
        m_cells.append(c);
    }
    ++m_revision;
    emit windowChanged2();
    update();
}

double Cells::edgeX(double x) const { return x <= m_fx ? headW() + x * m_zoom : std::max(headW() + m_fx * m_zoom, headW() + (x - m_x) * m_zoom); }
double Cells::edgeY(double y) const { return y <= m_fy ? headH() + y * m_zoom : std::max(headH() + m_fy * m_zoom, headH() + (y - m_y) * m_zoom); }

int Cells::find(const QList<Line> &l, double at)
{
    auto it = std::upper_bound(l.begin(), l.end(), at, [](double v, const Line &x) { return v < x.at; });
    return it == l.begin() ? 0 : int(it - l.begin()) - 1;
}

QRectF Cells::cell(int r, int c) const
{
    if (!m_row.contains(r) || !m_col.contains(c))
        return {};
    if (const auto m = m_merged.constFind(key(r, c)); m != m_merged.constEnd())
        return m_merges.at(*m).rect;
    return QRectF(m_col[c].at, m_row[r].at, m_col[c].size, m_row[r].size);
}

QVariantMap Cells::at(double x, double y) const
{
    if (m_rows.isEmpty() || m_cols.isEmpty())
        return {};
    const double hx = x - headW(), hy = y - headH();
    const double sx = hx / m_zoom + (hx >= m_fx * m_zoom ? m_x : 0), sy = hy / m_zoom + (hy >= m_fy * m_zoom ? m_y : 0);
    const int ci = find(m_cols, std::max(0., sx)), ri = find(m_rows, std::max(0., sy));
    QVariantMap out{{QStringLiteral("r"), m_rows[ri].i}, {QStringLiteral("c"), m_cols[ci].i}};
    out[QStringLiteral("what")] = hx < 0 && hy < 0 ? QStringLiteral("all") : hy < 0 ? QStringLiteral("col") : hx < 0 ? QStringLiteral("row") : QStringLiteral("cell");
    // near a line between two headings: the column or row before it is sized there
    const double near = 4 / m_zoom;
    if (hy < 0 && hx >= 0) {
        if (sx > m_cols[ci].at + m_cols[ci].size - near)
            out[QStringLiteral("border")] = m_cols[ci].i;
        else if (sx < m_cols[ci].at + near && ci > 0)
            out[QStringLiteral("border")] = m_cols[ci - 1].i;
    } else if (hx < 0 && hy >= 0) {
        if (sy > m_rows[ri].at + m_rows[ri].size - near)
            out[QStringLiteral("border")] = m_rows[ri].i;
        else if (sy < m_rows[ri].at + near && ri > 0)
            out[QStringLiteral("border")] = m_rows[ri - 1].i;
    }
    if (hx >= 0 && hy >= 0) {
        const int i = m_at.value(key(m_rows[ri].i, m_cols[ci].i), -1);
        if (i >= 0) {
            const Cell &c = m_cells.at(i);
            const double right = m_cols[ci].at + m_cols[ci].size - sx, low = m_rows[ri].at + m_rows[ri].size - sy;
            out[QStringLiteral("filter")] = c.filter && right < 16 && low < 18;
            out[QStringLiteral("check")] = c.check >= 0 && std::abs(right - m_cols[ci].size / 2) < 9;
            out[QStringLiteral("checked")] = c.check == 1;
            out[QStringLiteral("comment")] = c.comment;
            out[QStringLiteral("link")] = c.link;
        }
    }
    return out;
}

void Cells::text(QPainter *p, const Cell &c, const QRectF &box, const QRectF &room)
{
    QFont f(c.font.isEmpty() ? m_family : c.font);
    // 11 points, what a sheet is written in, are the window's own text size
    double px = c.size * 0.909 * m_zoom;
    if (c.vs)
        px *= 0.68;
    f.setPixelSize(std::max(4, int(std::round(px))));
    f.setWeight(c.bold ? QFont::ExtraBold : c.font.isEmpty() ? QFont::DemiBold : QFont::Normal);
    f.setItalic(c.italic);
    f.setUnderline(c.underline || c.link);
    f.setStrikeOut(c.strike);
    p->setFont(f);
    p->setPen(c.link && !c.ink.isValid() && !c.fill.isValid() ? m_accent : readable(c.ink, c.fill, m_ink));
    const double pad = 5 * m_zoom, in = c.indent * 9 * m_zoom;
    QRectF at = room.adjusted(pad + (c.align == 0 ? in : 0), 0, -pad - (c.align == 2 ? in : 0) - (c.filter ? 14 * m_zoom : 0), 0);
    if (c.icon >= 0)
        at.setLeft(std::max(at.left(), box.left() + 18 * m_zoom));
    if (c.rotation) {
        p->save();
        p->setClipRect(box, Qt::IntersectClip);
        p->translate(box.center());
        p->rotate(c.rotation > 90 && c.rotation <= 180 ? c.rotation - 90 : -c.rotation);
        p->drawText(QRectF(-box.height() - box.width(), -box.height(), 2 * (box.height() + box.width()), 2 * box.height()), Qt::AlignCenter | Qt::TextDontClip, c.text);
        p->restore();
        return;
    }
    if (c.shrink && !c.wrap) {
        const double had = QFontMetricsF(f).horizontalAdvance(c.text), has = std::max(4.0, box.width() - 2 * pad - in);
        if (had > has) {
            f.setPixelSize(std::max(4, int(std::floor(f.pixelSize() * has / had))));
            p->setFont(f);
        }
    }
    const int h = c.align == 2 ? Qt::AlignRight : c.align == 1 ? Qt::AlignHCenter : Qt::AlignLeft;
    const int v = c.v == 0 || c.vs > 0 ? Qt::AlignTop : c.v == 1 || std::abs(box.height() - 20 * m_zoom) < 5 * m_zoom ? Qt::AlignVCenter : Qt::AlignBottom;
    if (c.wrap) {
        p->save();
        p->setClipRect(box, Qt::IntersectClip);
        p->drawText(at, h | v | Qt::TextWordWrap, c.text);
        p->restore();
        return;
    }
    QString t = c.text;
    const QFontMetricsF m(f);
    if (c.number && m.horizontalAdvance(t) > at.width() + 1) {
        // a number that doesn't fit is never cut: what is left could be read as another
        t = QString(std::max(1, int(at.width() / std::max(1., m.horizontalAdvance(u'#')))), u'#');
    }
    p->save();
    p->setClipRect(room, Qt::IntersectClip);
    p->drawText(at, h | v | Qt::TextSingleLine | Qt::TextDontClip, t);
    p->restore();
}

void Cells::pane(QPainter *p, const QRectF &clip, double ox, double oy, bool frozenCols, bool frozenRows)
{
    if (clip.width() <= 0 || clip.height() <= 0)
        return;
    p->save();
    p->setClipRect(clip);
    const double hw = headW(), hh = headH();
    auto X = [&](double x) { return std::round(hw + (x - ox) * m_zoom); };
    auto Y = [&](double y) { return std::round(hh + (y - oy) * m_zoom); };
    auto seen = [&](const QRectF &r) { return r.intersects(clip); };
    auto boxOf = [&](const Cell &c) {
        if (const auto m = m_merged.constFind(key(c.r, c.c)); m != m_merged.constEnd()) {
            const QRectF r = m_merges.at(*m).rect;
            return QRectF(QPointF(X(r.left()), Y(r.top())), QPointF(X(r.right()), Y(r.bottom())));
        }
        const Line r = m_row.value(c.r), k = m_col.value(c.c);
        return QRectF(QPointF(X(k.at), Y(r.at)), QPointF(X(k.at + k.size), Y(r.at + r.size)));
    };
    p->setPen(Qt::NoPen);
    if (m_lines) {
        QColor l = m_line;
        for (const Line &c : std::as_const(m_cols))
            if ((c.i < m_fc) == frozenCols)
                p->fillRect(QRectF(X(c.at + c.size) - 1, clip.top(), 1, clip.height()), l);
        for (const Line &r : std::as_const(m_rows))
            if ((r.i < m_fr) == frozenRows)
                p->fillRect(QRectF(clip.left(), Y(r.at + r.size) - 1, clip.width(), 1), l);
        // no lines through merged cells
        p->setCompositionMode(QPainter::CompositionMode_Clear);
        for (const Merge &m : std::as_const(m_merges)) {
            const QRectF b(QPointF(X(m.rect.left()), Y(m.rect.top())), QPointF(X(m.rect.right()) - 1, Y(m.rect.bottom()) - 1));
            if (seen(b))
                p->fillRect(b, Qt::transparent);
        }
        p->setCompositionMode(QPainter::CompositionMode_SourceOver);
    }
    auto covered = [&](const Cell &c) {
        const auto m = m_merged.constFind(key(c.r, c.c));
        return m != m_merged.constEnd() && (m_merges.at(*m).r0 != c.r || m_merges.at(*m).c0 != c.c);
    };
    for (const Cell &c : std::as_const(m_cells)) {
        const QRectF b = boxOf(c);
        if (!seen(b) || covered(c))
            continue;
        if (c.fill.isValid())
            p->fillRect(b, c.fill);
        if (c.bar.isValid()) {
            // softened: the number on it has to be read
            QColor k = c.bar;
            k.setAlphaF(0.34f);
            const double w = std::round((b.width() - 3) * std::clamp(c.part, 0., 1.));
            p->fillRect(QRectF(b.left() + 1, b.top() + 1, std::max(1., w), b.height() - 3), k);
        }
        if (c.spark >= 0) {
            p->save();
            p->translate(b.left() + 2 * m_zoom, b.top() + 2 * m_zoom);
            p->scale(m_zoom, m_zoom);
            p->setRenderHint(QPainter::Antialiasing);
            Drawing::draw(p, m_sparks.at(c.spark).toArray(), m_family, m_ink);
            p->restore();
        }
        if (c.icon >= 0) {
            static const QColor three[] = {QColor(0xd9, 0x6a, 0x5c), QColor(0xe0, 0xb4, 0x5a), QColor(0x8f, 0xb8, 0x6a)};
            const double at = c.icons > 1 ? double(c.icon) / (c.icons - 1) : 1;
            p->setRenderHint(QPainter::Antialiasing);
            p->setBrush(three[std::clamp(int(std::round(at * 2)), 0, 2)]);
            const double d = 5 * m_zoom;
            const QPointF o(b.left() + 10 * m_zoom, b.center().y());
            // the shape says it too, not the color alone: up, level, down
            if (at > 0.67)
                p->drawPolygon(QPolygonF{o + QPointF(0, -d), o + QPointF(d, d * 0.8), o + QPointF(-d, d * 0.8)});
            else if (at < 0.33)
                p->drawPolygon(QPolygonF{o + QPointF(0, d), o + QPointF(d, -d * 0.8), o + QPointF(-d, -d * 0.8)});
            else
                p->drawRect(QRectF(o.x() - d, o.y() - d * 0.35, 2 * d, d * 0.7));
            p->setRenderHint(QPainter::Antialiasing, false);
        }
    }
    // borders over every fill
    for (const Cell &c : std::as_const(m_cells)) {
        const QRectF b = boxOf(c);
        if (!seen(b.adjusted(-2, -2, 2, 2)))
            continue;
        for (int i = 0; i < 4; ++i) {
            const QJsonArray &e = c.edges[i];
            if (e.isEmpty())
                continue;
            const double w = std::max(1., std::round(e[0].toDouble() * m_zoom * 0.8));
            const int dash = e[1].toInt();
            QColor k(e[2].toString());
            if (!k.isValid() || luminance(k) < 0.02)
                k = m_ink;
            QPen pen(k, dash == 3 ? 1 : w, dash == 1 ? Qt::DashLine : dash == 2 ? Qt::DotLine : dash == 4 ? Qt::DashDotLine : Qt::SolidLine, Qt::FlatCap);
            p->setPen(pen);
            const double x = i == 0 ? b.left() - 0.5 : b.right() - 0.5, y = i == 2 ? b.top() - 0.5 : b.bottom() - 0.5;
            const QLineF l = i < 2 ? QLineF(x, b.top() - 1, x, b.bottom()) : QLineF(b.left() - 1, y, b.right(), y);
            p->drawLine(l);
            if (dash == 3)
                p->drawLine(i < 2 ? l.translated(i ? -2 : 2, 0) : l.translated(0, i == 2 ? 2 : -2));
        }
        p->setPen(Qt::NoPen);
    }
    p->setRenderHint(QPainter::Antialiasing);
    for (const Cell &c : std::as_const(m_cells)) {
        const QRectF b = boxOf(c);
        if (b.top() > clip.bottom() || b.bottom() < clip.top() || covered(c))
            continue;
        if (c.check >= 0) {
            const double d = 13 * m_zoom;
            const QRectF k(b.center().x() - d / 2, b.center().y() - d / 2, d, d);
            p->setPen(QPen(c.check ? m_accent : m_faint, 1.4));
            p->setBrush(c.check ? m_accent : QColor(Qt::transparent));
            p->drawRoundedRect(k, 3, 3);
            if (c.check) {
                p->setPen(QPen(m_head, 2, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
                p->drawPolyline(QPolygonF{k.topLeft() + QPointF(d * .25, d * .52), k.topLeft() + QPointF(d * .43, d * .7), k.topLeft() + QPointF(d * .76, d * .32)});
            }
            p->setPen(Qt::NoPen);
            p->setBrush(Qt::NoBrush);
        }
        if (!c.text.isEmpty()) {
            QRectF room = b.adjusted(0, 0, -1, 0);
            // words go on over the empty cells beside them
            if (!c.number && !c.wrap && !c.rotation && !m_merged.contains(key(c.r, c.c))) {
                auto open = [&](int col) { const int i = m_at.value(key(c.r, col), -1); return (i < 0 || (m_cells.at(i).text.isEmpty() && m_cells.at(i).check < 0)) && !m_merged.contains(key(c.r, col)); };
                if (c.align != 2)
                    for (int col = c.c + 1; m_col.contains(col) && open(col) && room.right() < clip.right(); ++col)
                        room.setRight(room.right() + m_col[col].size * m_zoom);
                if (c.align != 0)
                    for (int col = c.c - 1; col >= 0 && m_col.contains(col) && open(col) && room.left() > clip.left(); --col)
                        room.setLeft(room.left() - m_col[col].size * m_zoom);
                if (c.align == 1) {     // still in the middle of its own cell
                    const double half = std::min(b.center().x() - room.left(), room.right() - b.center().x());
                    room.setLeft(b.center().x() - half);
                    room.setRight(b.center().x() + half);
                }
            }
            if (seen(room))
                text(p, c, b, room);
        }
        if (c.comment) {
            p->setPen(Qt::NoPen);
            p->setBrush(m_accent);
            const double d = 6 * m_zoom;
            p->drawPolygon(QPolygonF{b.topRight() - QPointF(d + 1, 0), b.topRight() - QPointF(1, 0), b.topRight() + QPointF(-1, d)});
        }
        if (c.filter) {
            const double d = 3.4 * m_zoom;
            const QPointF o(b.right() - 9 * m_zoom, b.center().y());
            p->setPen(QPen(readable(QColor(), c.fill, m_faint), std::max(1.2, 1.5 * m_zoom), Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
            p->setBrush(Qt::NoBrush);
            p->drawPolyline(QPolygonF{o + QPointF(-d, -d / 2), o + QPointF(0, d / 2), o + QPointF(d, -d / 2)});
        }
    }
    p->restore();
}

void Cells::paint(QPainter *p)
{
    if (m_rows.isEmpty() || m_cols.isEmpty())
        return;
    const double w = width(), h = height(), hw = headW(), hh = headH();
    const double fx = std::round(hw + m_fx * m_zoom), fy = std::round(hh + m_fy * m_zoom);
    pane(p, QRectF(fx, fy, w - fx, h - fy), m_x, m_y, false, false);
    if (m_fc)
        pane(p, QRectF(hw, fy, fx - hw, h - fy), 0, m_y, true, false);
    if (m_fr)
        pane(p, QRectF(fx, hh, w - fx, fy - hh), m_x, 0, false, true);
    if (m_fr && m_fc)
        pane(p, QRectF(hw, hh, fx - hw, fy - hh), 0, 0, true, true);
    QColor strong = m_faint;
    strong.setAlphaF(0.6f);
    if (m_fc)
        p->fillRect(QRectF(fx - 1, 0, 1, h), strong);
    if (m_fr)
        p->fillRect(QRectF(0, fy - 1, w, 1), strong);
    if (!m_heads)
        return;

    // the letters and the numbers
    auto within = [&](int i, bool col) {
        for (const QVariant &v : m_chosen) {
            const QVariantList r = v.toList();
            if (r.size() == 4 && i >= r[col ? 1 : 0].toInt() && i <= r[col ? 3 : 2].toInt())
                return true;
        }
        return false;
    };
    QFont f(m_family);
    f.setPixelSize(std::max(6, int(std::round(8.4 * m_zoom))));
    f.setWeight(QFont::Bold);
    p->setFont(f);
    QColor on = m_ink;
    on.setAlphaF(0.12f);
    for (int pass = 0; pass < 2; ++pass) {          // scrolled, then frozen
        for (const Line &c : std::as_const(m_cols)) {
            if ((c.i < m_fc) != (pass == 1))
                continue;
            const double a = std::round(hw + (c.at - (pass ? 0 : m_x)) * m_zoom), b = std::round(hw + (c.at + c.size - (pass ? 0 : m_x)) * m_zoom);
            const QRectF full(a, 0, b - a - 1, hh - 1), r = full.intersected(QRectF(pass ? hw : fx, 0, w, hh));
            if (r.isEmpty())
                continue;
            const bool now = within(c.i, true);
            p->save();
            p->setClipRect(r);
            if (now)
                p->fillRect(r, on);
            p->setPen(now ? m_ink : m_faint);
            p->drawText(full, Qt::AlignCenter, letters(c.i));
            p->restore();
        }
        for (const Line &l : std::as_const(m_rows)) {
            if ((l.i < m_fr) != (pass == 1))
                continue;
            const double a = std::round(hh + (l.at - (pass ? 0 : m_y)) * m_zoom), b = std::round(hh + (l.at + l.size - (pass ? 0 : m_y)) * m_zoom);
            const QRectF full(0, a, hw - 1, b - a - 1), r = full.intersected(QRectF(0, pass ? hh : fy, hw, h));
            if (r.isEmpty())
                continue;
            const bool now = within(l.i, false);
            p->save();
            p->setClipRect(r);
            if (now)
                p->fillRect(r, on);
            p->setPen(now ? m_ink : m_faint);
            p->drawText(full, Qt::AlignCenter, QString::number(l.i + 1));
            p->restore();
        }
    }
    p->fillRect(QRectF(0, hh - 1, w, 1), m_line);
    p->fillRect(QRectF(hw - 1, 0, 1, h), m_line);
}

// ── charts

Drawing::Drawing(QQuickItem *parent) : QQuickPaintedItem(parent)
{
    setAntialiasing(true);
    connect(this, &Drawing::changed, this, [this] { update(); });
}

void Drawing::paint(QPainter *p)
{
    if (m_w <= 0 || m_h <= 0)
        return;
    p->setRenderHint(QPainter::Antialiasing);
    p->scale(width() / m_w, height() / m_h);
    draw(p, QJsonArray::fromVariantList(m_prims), m_family, m_ink);
}

void Drawing::draw(QPainter *p, const QJsonArray &prims, const QString &family, const QColor &ink)
{
    // a gray is as far from the ground here as it was from the paper
    auto fit = [&](const QString &s, bool text) {
        QColor c(s);
        if (!c.isValid())
            return QColor(Qt::transparent);
        const int most = std::max({c.red(), c.green(), c.blue()}), least = std::min({c.red(), c.green(), c.blue()});
        if (most - least < 26) {
            const double far = 1 - (most + least) / 510.;
            QColor k = ink;
            k.setAlphaF(float(c.alphaF() * (far < 0.02 ? 0 : text ? std::clamp(0.45 + far * 0.6, 0., 1.) : std::clamp(far * 0.8, 0.09, 1.))));
            return k;
        }
        if (text || c.alpha() == 255)
            return Cells::readable(c, {}, ink);
        return c;
    };
    auto pen = [&](const QJsonValue &v) { const QJsonArray a = v.toArray(); return a.isEmpty() ? QPen(Qt::NoPen) : QPen(fit(a[0].toString(), false), a[1].toDouble()); };
    auto brush = [&](const QJsonValue &v) { return v.isString() ? QBrush(fit(v.toString(), false)) : QBrush(Qt::NoBrush); };
    auto points = [](const QJsonArray &a) { QPolygonF g; for (const QJsonValue &v : a) g << QPointF(v[0].toDouble(), v[1].toDouble()); return g; };
    for (const QJsonValue &v : prims) {
        const QJsonObject o = v.toObject();
        const QString k = o[u"k"].toString();
        auto n = [&](QStringView key) { return o[key].toDouble(); };
        if (k == u"r") {
            p->setPen(pen(o[u"s"]));
            p->setBrush(brush(o[u"f"]));
            p->drawRoundedRect(QRectF(n(u"x"), n(u"y"), n(u"w"), n(u"h")), n(u"r"), n(u"r"));
        } else if (k == u"l") {
            QPen q(fit(o[u"c"].toString(), false), n(u"w"), o[u"d"].toBool() ? Qt::DashLine : Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin);
            p->setPen(q);
            p->setBrush(Qt::NoBrush);
            p->drawPolyline(points(o[u"p"].toArray()));
        } else if (k == u"p") {
            p->setPen(pen(o[u"s"]));
            p->setBrush(brush(o[u"f"]));
            p->drawPolygon(points(o[u"p"].toArray()));
        } else if (k == u"c") {
            p->setPen(pen(o[u"s"]));
            p->setBrush(brush(o[u"f"]));
            p->drawEllipse(QPointF(n(u"x"), n(u"y")), n(u"r"), n(u"r"));
        } else if (k == u"w") {
            // angles from the top, clockwise, in radians
            const QPointF at(n(u"x"), n(u"y"));
            const double a = 90 - n(u"a") * 180 / M_PI, span = -(n(u"b") - n(u"a")) * 180 / M_PI, big = n(u"o"), small = n(u"i");
            const QRectF outer(at.x() - big, at.y() - big, 2 * big, 2 * big), inner(at.x() - small, at.y() - small, 2 * small, 2 * small);
            QPainterPath path;
            path.arcMoveTo(outer, a);
            path.arcTo(outer, a, span);
            if (small > 0)
                path.arcTo(inner, a + span, -span);
            else
                path.lineTo(at);
            path.closeSubpath();
            p->setPen(pen(o[u"s"]));
            p->setBrush(brush(o[u"f"]));
            p->drawPath(path);
        } else if (k == u"t") {
            QFont f(family);
            f.setPixelSize(std::max(5, int(std::round(n(u"z") * 0.95))));
            f.setWeight(o[u"b"].toBool() ? QFont::Bold : QFont::DemiBold);
            p->setFont(f);
            p->setPen(fit(o[u"c"].toString(), true));
            const int h = o[u"h"].toInt(), a = o[u"v"].toInt();
            p->save();
            p->translate(n(u"x"), n(u"y"));
            p->rotate(n(u"e"));
            const QRectF box(h == 0 ? 0 : h == 1 ? -2000 : -4000, a == 0 ? 0 : a == 1 ? -200 : -400, 4000, 400);
            p->drawText(box, (h == 0 ? Qt::AlignLeft : h == 1 ? Qt::AlignHCenter : Qt::AlignRight) | (a == 0 ? Qt::AlignTop : a == 1 ? Qt::AlignVCenter : Qt::AlignBottom) | Qt::TextSingleLine, o[u"t"].toString());
            p->restore();
        }
    }
}

// ── a formula being written

void FormulaInk::highlightBlock(const QString &text)
{
    const int from = currentBlock().position(), to = from + text.size();
    for (const QVariant &v : std::as_const(m_refs)) {
        const QVariantMap r = v.toMap();
        const int a = std::max(from, r.value(QStringLiteral("a")).toInt()), b = std::min(to, r.value(QStringLiteral("b")).toInt());
        if (a < b && !m_colors.isEmpty())
            setFormat(a - from, b - a, m_colors.at(r.value(QStringLiteral("color")).toInt() % m_colors.size()).value<QColor>());
    }
}

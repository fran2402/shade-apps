#include "layout.h"

#include <algorithm>
#include <vector>

namespace {
struct Size { double w, h; };
struct Box { double x, y, w, h; };

Size size(const QVariant &v)
{
    const QVariantMap m = v.toMap();
    return {m.value(QStringLiteral("w")).toDouble(), m.value(QStringLiteral("h")).toDouble()};
}
bool wide(Size s) { return s.w > s.h + 0.5; }
Size laid(Size s, bool lying) { return lying == (s.w > s.h) ? s : Size{s.h, s.w}; }

// how much a page can grow in a place
double grown(Size page, Size place, bool fill)
{
    const double a = place.w / page.w, b = place.h / page.h;
    return fill ? qMax(a, b) : qMin(a, b);
}
} // namespace

QVariantList layOut(const QVariantList &sizes, const QVariantMap &how)
{
    const auto word = [&](const char *k) { return how.value(QLatin1String(k)).toString(); };
    const QString layout = word("layout"), scaling = word("scaling"), order = word("order"), way = word("orientation"), set = word("pageSet");
    const bool booklet = layout == QLatin1String("booklet"), poster = layout == QLatin1String("poster");
    const bool duplex = how.value(QStringLiteral("duplex")).toBool() || booklet, border = how.value(QStringLiteral("border")).toBool();
    const int count = int(sizes.size());

    std::vector<int> list;
    if (how.contains(QStringLiteral("pages"))) {
        for (const QVariant &p : how.value(QStringLiteral("pages")).toList())
            if (p.toInt() >= 0 && p.toInt() < count)
                list.push_back(p.toInt());
    } else {
        for (int i = 0; i < count; ++i)
            list.push_back(i);
    }
    if (set == QLatin1String("odd") || set == QLatin1String("even"))
        list.erase(std::remove_if(list.begin(), list.end(), [&](int i) { return (i % 2 == 0) != (set == QLatin1String("odd")); }), list.end());
    if (list.empty())
        return {};

    const Size first = size(sizes[list[0]]);
    Size paper = size(how.value(QStringLiteral("paper")));
    const bool own = paper.w <= 0 || paper.h <= 0;     // no paper: as large as the pages
    if (own)
        paper = first;
    const double margin = qBound(0.0, how.value(QStringLiteral("margin")).toDouble(), qMin(paper.w, paper.h) * 0.4);

    // the grid, and whether the sheet lies on its side: what leaves the pages largest
    const int up = booklet ? 2 : poster ? 1 : qBound(1, how.value(QStringLiteral("up")).toInt(), 64);
    int cols = 1, rows = 1;
    bool lying = way == QLatin1String("landscape") || (way.isEmpty() && wide(first));
    if (booklet) {
        cols = 2;
        lying = true;
    } else if (up > 1) {
        double best = 0;
        for (const bool l : {wide(first), !wide(first)}) {
            if (!way.isEmpty() && l != (way == QLatin1String("landscape")))
                continue;
            const Size s = laid(paper, l);
            for (int c = 1; c <= up; ++c) {
                if (up % c)
                    continue;
                const double k = grown(first, {(s.w - 2 * margin) / c, (s.h - 2 * margin) / (up / c)}, false);
                if (k > best * 1.001) {
                    best = k;
                    cols = c;
                    rows = up / c;
                    lying = l;
                }
            }
        }
    }

    QVariantList sides;
    // `page` in its place on a side
    const auto put = [&](QVariantList &items, int page, Box cell) {
        if (page < 0)
            return;
        const Size p = size(sizes[page]), place{cell.w, cell.h};
        const double k = up > 1 ? grown(p, place, false)
                       : scaling == QLatin1String("none") ? 1
                       : scaling == QLatin1String("percent") ? qBound(1.0, how.value(QStringLiteral("percent")).toDouble(), 1000.0) / 100
                       : grown(p, place, scaling == QLatin1String("fill"));
        const double w = p.w * k, h = p.h * k;
        items << QVariantMap{{QStringLiteral("page"), page},
            {QStringLiteral("x"), cell.x + (cell.w - w) / 2}, {QStringLiteral("y"), cell.y + (cell.h - h) / 2}, {QStringLiteral("w"), w}, {QStringLiteral("h"), h},
            {QStringLiteral("cx"), cell.x}, {QStringLiteral("cy"), cell.y}, {QStringLiteral("cw"), cell.w}, {QStringLiteral("ch"), cell.h}};
    };
    const auto side = [&](Size s, const QVariantList &items) {
        sides << QVariantMap{{QStringLiteral("w"), s.w}, {QStringLiteral("h"), s.h}, {QStringLiteral("border"), border}, {QStringLiteral("items"), items}};
    };

    if (poster) {
        const int n = qBound(2, how.value(QStringLiteral("poster")).toInt(), 6);
        for (const int page : list) {
            const Size p = size(sizes[page]);
            const Size s = laid(paper, way.isEmpty() ? wide(p) : way == QLatin1String("landscape"));
            const double iw = s.w - 2 * margin, ih = s.h - 2 * margin, k = grown(p, {iw * n, ih * n}, scaling == QLatin1String("fill"));
            const double w = p.w * k, h = p.h * k, left = (iw * n - w) / 2, top = (ih * n - h) / 2;
            for (int r = 0; r < n; ++r)
                for (int c = 0; c < n; ++c)
                    side(s, {QVariantMap{{QStringLiteral("page"), page},
                        {QStringLiteral("x"), margin + left - c * iw}, {QStringLiteral("y"), margin + top - r * ih}, {QStringLiteral("w"), w}, {QStringLiteral("h"), h},
                        {QStringLiteral("cx"), margin}, {QStringLiteral("cy"), margin}, {QStringLiteral("cw"), iw}, {QStringLiteral("ch"), ih}}});
        }
    } else {
        if (booklet) {
            // folded in the middle: the outermost sheet has the last page beside the first
            while (list.size() % 4)
                list.push_back(-1);
            std::vector<int> folded;
            for (int a = 0, z = int(list.size()) - 1; a < z; a += 2, z -= 2)
                for (const int i : {z, a, a + 1, z - 1})
                    folded.push_back(list[i]);
            list = folded;
        }
        const double gap = up > 1 && !booklet ? qMin(2.0, margin / 2) : 0;
        for (size_t start = 0; start < list.size(); start += up) {
            const Size page = list[start] >= 0 ? size(sizes[list[start]]) : first;
            // one to a side: each side lies as its page does
            const Size s = up > 1 ? laid(paper, lying) : own && way.isEmpty() ? page : laid(own ? page : paper, way.isEmpty() ? wide(page) : lying);
            const double w = (s.w - 2 * margin) / cols, h = (s.h - 2 * margin) / rows;
            QVariantList items;
            for (int i = 0; i < up && start + i < list.size(); ++i) {
                int c = order == QLatin1String("down") ? i / rows : i % cols;
                const int r = order == QLatin1String("down") ? i % rows : i / cols;
                if (order == QLatin1String("rtl"))
                    c = cols - 1 - c;
                put(items, list[start + i], {margin + c * w + gap, margin + r * h + gap, w - 2 * gap, h - 2 * gap});
            }
            side(s, items);
        }
    }

    if (how.value(QStringLiteral("reverse")).toBool()) {
        if (!duplex) {
            std::reverse(sides.begin(), sides.end());
        } else {
            // the sheets change places, not their fronts and backs
            if (sides.size() % 2)
                side(size(sides.last()), {});
            QVariantList other;
            for (qsizetype i = sides.size() - 2; i >= 0; i -= 2)
                other << sides[i] << sides[i + 1];
            sides = other;
        }
    }
    return sides;
}

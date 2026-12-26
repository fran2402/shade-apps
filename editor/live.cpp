#include "live.h"

#include <QFont>
#include <QRegularExpression>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>

static constexpr int kMostLines = 10000;     // beyond it a file is shown as it is: drawing it all anew takes too long

// ---------------------------------------------------------------------------- reading a line

Md::Line Md::line(const QString &t)
{
    static const QRegularExpression quote(QStringLiteral("^ {0,3}(?:> ?)+"));
    static const QRegularExpression rule(QStringLiteral("^ {0,3}([-*_])(?:[ \\t]*\\1){2,}[ \\t]*$"));
    static const QRegularExpression heading(QStringLiteral("^ {0,3}(#{1,6})(?:[ \\t]+|$)"));
    static const QRegularExpression item(QStringLiteral("^([ \\t]*)(?:([-*+])|(\\d{1,9})[.)])(?:[ \\t]+|$)(?:(\\[[ xX]\\])(?:[ \\t]+|$))?"));
    Line l;
    if (const auto m = quote.match(t); m.hasMatch())
        l.quote = int(m.capturedEnd());
    const QString rest = t.mid(l.quote);
    l.text = l.mark = l.quote;
    if (rule.match(rest).hasMatch()) {
        l.rule = true;
    } else if (const auto m = heading.match(rest); m.hasMatch()) {
        l.heading = int(m.capturedLength(1));
        l.mark = l.quote + int(m.capturedStart(1));
        l.text = l.quote + int(m.capturedEnd());
    } else if (const auto m = item.match(rest); m.hasMatch()) {
        l.indent = int(m.capturedLength(1));
        l.mark = l.quote + l.indent;
        l.list = m.capturedLength(4) ? Line::Task : m.capturedLength(3) ? Line::Number : Line::Bullet;
        l.number = m.captured(3).toInt();
        if (l.list == Line::Task) {
            l.box = l.quote + int(m.capturedStart(4));
            l.done = t[l.box + 1] != QLatin1Char(' ');
        }
        l.text = l.quote + int(m.capturedEnd());
    } else {
        while (l.text < t.size() && t[l.text].isSpace())
            ++l.text;
        l.indent = l.text - l.quote;
        l.mark = l.text;
    }
    return l;
}

static int runAt(const QString &t, int i)
{
    int n = i;
    while (n < t.size() && t[n] == t[i])
        ++n;
    return n - i;
}

// the ) that ends a link's address, or -1
static int addressEnd(const QString &t, int i)
{
    int depth = 1;
    for (; i < t.size(); ++i) {
        if (t[i] == QLatin1Char('\\')) ++i;
        else if (t[i] == QLatin1Char('(')) ++depth;
        else if (t[i] == QLatin1Char(')') && !--depth) return i;
    }
    return -1;
}
// the ] that belongs to the [ before i, or -1
static int labelEnd(const QString &t, int i)
{
    int depth = 1;
    for (; i < t.size(); ++i) {
        if (t[i] == QLatin1Char('\\')) { ++i; continue; }
        if (t[i] == QLatin1Char('`')) {
            const int n = runAt(t, i);
            int j = i + n;
            while (j < t.size() && !(t[j] == QLatin1Char('`') && runAt(t, j) == n))
                j += t[j] == QLatin1Char('`') ? runAt(t, j) : 1;
            i = j < t.size() ? j + n - 1 : i + n - 1;
            continue;
        }
        if (t[i] == QLatin1Char('[')) ++depth;
        else if (t[i] == QLatin1Char(']') && !--depth) return i;
    }
    return -1;
}

// CommonMark's emphasis rules, on one line
QList<Md::Span> Md::spans(const QString &t, int from)
{
    static const QRegularExpression angle(QStringLiteral("<([A-Za-z][A-Za-z0-9+.-]{1,31}:[^\\s<>]*)>"));
    static const QRegularExpression bare(QStringLiteral("https?://[^\\s<>]+"));
    struct Run { QChar c; int at, len, whole; bool opens, closes; };
    QList<Span> out;
    QList<Run> runs;
    QList<QPair<int, int>> skip;             // the ends of links: [close, to)
    auto punct = [](QChar c) { return c.isPunct() || c.isSymbol(); };

    for (int i = from; i < t.size();) {
        if (!skip.isEmpty() && i == skip.last().first) {
            i = skip.takeLast().second;
            continue;
        }
        const QChar c = t[i];
        if (c == QLatin1Char('\\') && i + 1 < t.size() && t[i + 1].unicode() < 128 && punct(t[i + 1])) {
            out.append({Escape, i, i + 1, i + 2, i + 2});
            i += 2;
        } else if (c == QLatin1Char('`')) {
            const int n = runAt(t, i);
            int j = i + n;
            while (j < t.size() && !(t[j] == c && runAt(t, j) == n))
                j += t[j] == c ? runAt(t, j) : 1;
            if (j < t.size())
                out.append({Code, i, i + n, j, j + n});
            i = j < t.size() ? j + n : i + n;
        } else if (c == QLatin1Char('<')) {
            const auto m = angle.match(t, i, QRegularExpression::NormalMatch, QRegularExpression::AnchorAtOffsetMatchOption);
            if (m.hasMatch())
                out.append({Address, i, i + 1, int(m.capturedEnd()) - 1, int(m.capturedEnd())});
            i = m.hasMatch() ? int(m.capturedEnd()) : i + 1;
        } else if (c == QLatin1Char('[')) {
            const int close = labelEnd(t, i + 1);
            const int end = close > i + 1 && close + 1 < t.size() && t[close + 1] == QLatin1Char('(') ? addressEnd(t, close + 2) : -1;
            if (end >= 0) {
                const bool image = i > from && t[i - 1] == QLatin1Char('!');
                out.append({image ? Image : Link, image ? i - 1 : i, i + 1, close, end + 1});
                skip.append({close, end + 1});
            }
            ++i;
        } else if (c == QLatin1Char('h') && (i == from || !t[i - 1].isLetterOrNumber())) {
            const auto m = bare.match(t, i, QRegularExpression::NormalMatch, QRegularExpression::AnchorAtOffsetMatchOption);
            if (!m.hasMatch()) { ++i; continue; }
            int end = int(m.capturedEnd());
            if (!skip.isEmpty())
                end = qMin(end, skip.last().first);
            while (end > i && QStringLiteral(".,;:!?'\"*_~)]").contains(t[end - 1]))
                --end;
            out.append({Address, i, i, end, end});
            i = end;
        } else if (c == QLatin1Char('*') || c == QLatin1Char('_') || c == QLatin1Char('~')) {
            const int n = runAt(t, i);
            const QChar before = i > from ? t[i - 1] : QChar(QLatin1Char(' ')), after = i + n < t.size() ? t[i + n] : QChar(QLatin1Char(' '));
            const bool left = !after.isSpace() && (!punct(after) || before.isSpace() || punct(before));
            const bool right = !before.isSpace() && (!punct(before) || after.isSpace() || punct(after));
            const bool low = c == QLatin1Char('_');
            if (c != QLatin1Char('~') || n == 2)
                runs.append({c, i, n, n, left && (!low || !right || punct(before)), right && (!low || !left || punct(after))});
            i += n;
        } else {
            ++i;
        }
    }

    const QList<Span> solid = out;           // links may hold emphasis, not cross it
    for (int k = 1; k < runs.size(); ++k) {
        while (runs[k].closes && runs[k].len > 0) {
            int o = k - 1;
            for (; o >= 0; --o) {
                const Run &a = runs[o], &b = runs[k];
                if (a.c != b.c || !a.opens || a.len <= 0)
                    continue;
                if ((a.closes || b.opens) && (a.whole + b.whole) % 3 == 0 && !(a.whole % 3 == 0 && b.whole % 3 == 0))
                    continue;
                break;
            }
            if (o < 0)
                break;
            Run &a = runs[o], &b = runs[k];
            const int use = a.len >= 2 && b.len >= 2 ? 2 : 1;
            const Span s{b.c == QLatin1Char('~') ? Strike : use == 2 ? Bold : Italic, a.at + a.len - use, a.at + a.len, b.at, b.at + use};
            a.len -= use;
            b.at += use;
            b.len -= use;
            for (int x = o + 1; x < k; ++x)
                runs[x].len = 0;
            const bool crosses = std::any_of(solid.begin(), solid.end(), [&](const Span &l) {
                return (l.kind == Link || l.kind == Image) && ((s.from < l.from && s.to > l.from && s.to < l.to) || (s.from > l.from && s.from < l.to && s.to > l.close));
            });
            if (!crosses)
                out.append(s);
        }
    }
    return out;
}

// ---------------------------------------------------------------------------- drawing it

Live::Live(QObject *parent) : QSyntaxHighlighter(parent)
{
    m_soon.setSingleShot(true);              // after the change that moved the cursor is over
    m_soon.setInterval(0);
    connect(&m_soon, &QTimer::timeout, this, &Live::look);
}

void Live::setSource(QQuickTextDocument *d)
{
    if (d == m_source)
        return;
    if (doc())
        doc()->disconnect(&m_soon);
    m_source = d;
    if (doc())
        connect(doc(), &QTextDocument::contentsChanged, &m_soon, qOverload<>(&QTimer::start));
    if (m_on)
        setDocument(doc());
    emit sourceChanged();
}

void Live::setOn(bool on)
{
    if (on == m_on)
        return;
    m_on = on;
    setDocument(on ? doc() : nullptr);
    emit onChanged();
    m_soon.start();
}

void Live::setColors(const QVariantMap &c)
{
    const auto inks = [](QVariantMap m) { m.remove(QStringLiteral("size")); return m; };
    const bool same = inks(c) == inks(m_colors);     // sizes are relative: another text size needs nothing here
    m_colors = c;
    auto col = [&](const char *k) { return c.value(QString::fromLatin1(k)).value<QColor>(); };
    m_text = col("text");
    m_muted = col("muted");
    m_faint = col("faint");
    m_accent = col("accent");
    m_code = col("code");
    m_well = col("well");
    if (!same && document())
        rehighlight();
    emit colorsChanged();
}

void Live::setCursor(int p) { if (p != m_cursor) { m_cursor = p; m_soon.start(); emit placeChanged(); } }
void Live::setFrom(int p) { if (p != m_from) { m_from = p; m_soon.start(); emit placeChanged(); } }
void Live::setTo(int p) { if (p != m_to) { m_to = p; m_soon.start(); emit placeChanged(); } }

// a block's state: 0, or the fence it is inside of or opens, as its length × 2 + (1 if of ~)
void Live::highlightBlock(const QString &t)
{
    static const QRegularExpression fence(QStringLiteral("^[ \\t]*(?:> ?)*[ \\t]*(`{3,}|~{3,})([^`]*)$"));
    if (document()->blockCount() > kMostLines)
        return;
    auto ink = [&](int from, int length, const QColor &c) {
        QTextCharFormat f;
        f.setForeground(c);
        setFormat(from, length, f);
    };

    const int in = qMax(0, previousBlockState());
    const auto m = fence.match(t);
    setCurrentBlockState(in);
    if (m.hasMatch()) {
        const int n = int(m.capturedLength(1)), tilde = m.captured(1)[0] == QLatin1Char('~');
        if (!in || (n >= in / 2 && tilde == in % 2 && m.captured(2).trimmed().isEmpty())) {
            setCurrentBlockState(in ? 0 : n * 2 + tilde);
            ink(0, int(t.size()), m_faint);
            return;
        }
    }
    if (in) {
        ink(0, int(t.size()), m_code);
        return;
    }

    const Md::Line l = Md::line(t);
    if (l.rule) {
        ink(0, int(t.size()), m_faint);
        return;
    }
    enum { Bold = 1, Italic = 2, Strike = 4, Code = 8, Link = 16, Mark = 32, Hidden = 64, Point = 128 };
    const int away = currentBlock().blockNumber() == m_open ? Mark : Hidden;
    QList<int> looks(t.size(), 0);
    auto add = [&](int from, int to, int what) { for (int i = from; i < to; ++i) looks[i] |= what; };
    if (l.quote)
        add(0, l.quote, Mark);
    if (l.heading)
        add(l.quote, l.text, away);
    else if (l.list)
        add(l.mark, l.text, Point);
    for (const Md::Span &s : Md::spans(t, l.text)) {
        static const int look[] = {Bold, Italic, Strike, Code, Link, Link, Link, 0};
        add(s.open, s.close, look[s.kind]);
        const int marks = s.kind == Md::Image ? Mark : away;
        add(s.from, s.open, marks);
        add(s.close, s.to, marks);
    }

    static const int steps[] = {0, 3, 2, 1, 0, 0, 0};        // Qt's: × 2, × 1.5, × 1.2, as the preview's
    for (int i = 0; i < t.size();) {
        int j = i + 1;
        while (j < t.size() && looks[j] == looks[i])
            ++j;
        const int k = looks[i];
        QTextCharFormat f;
        if (k & Hidden) {                    // there, but next to no width: the text can't lose it
            f.setProperty(QTextFormat::FontPixelSize, 1);
            f.setFontLetterSpacingType(QFont::AbsoluteSpacing);
            f.setFontLetterSpacing(-0.6);    // its width at that size: a long address would leave a gap
            f.setForeground(Qt::transparent);
        } else {
            f.setForeground(k & Mark ? m_faint : k & (Link | Point) ? m_accent : k & Code ? m_code : l.done ? m_faint : l.quote ? m_muted : m_text);
            if (l.heading) {
                f.setProperty(QTextFormat::FontSizeAdjustment, steps[l.heading]);
                f.setFontWeight(QFont::ExtraBold);
            }
            if (k & Bold)                    // from SemiBold up, Bold alone is too close to read as bold
                f.setFontWeight(QFont::ExtraBold);
            if (k & Italic)
                f.setFontItalic(true);
            if ((k & Code) && !(k & Mark))
                f.setBackground(m_well);
            if ((k & Link) && !(k & Mark))
                f.setFontUnderline(true);
            if ((k & Strike) || (l.done && !(k & Point)))
                f.setFontStrikeOut(true);
            f.setUnderlineColor(k & Link ? m_accent : l.done ? m_faint : m_text);   // Qt Quick draws every line in it
        }
        setFormat(i, j - i, f);
        i = j;
    }
}

bool Live::fenced(const QTextBlock &b) const
{
    return m_on && (qMax(0, b.userState()) || qMax(0, b.previous().userState()));
}

// ---------------------------------------------------------------------------- marks round a piece of a line

static const QString kMarks[] = {QStringLiteral("**"), QStringLiteral("*"), QStringLiteral("~~"), QStringLiteral("`")};

static bool wordly(QChar c) { return c.isLetterOrNumber() || c == QLatin1Char('\''); }

// a line with a selection in it; the changes keep the selection on the same characters
struct Piece {
    QString t;
    int from, to;
    int start = 0;                           // of the text after a list or heading mark

    void cut(int at, int n)
    {
        t.remove(at, n);
        auto fix = [&](int &p) { p = p >= at + n ? p - n : qMin(p, at); };
        fix(from);
        fix(to);
    }
    void trim()
    {
        from = qBound(start, from, int(t.size()));
        to = qBound(from, to, int(t.size()));
        while (from < to && t[from].isSpace()) ++from;
        while (to > from && t[to - 1].isSpace()) --to;
    }
    // no selection: the word the cursor is inside of
    void word()
    {
        if (from != to || from <= start || from >= t.size() || !wordly(t[from - 1]) || !wordly(t[from]))
            return;
        while (from > start && wordly(t[from - 1])) --from;
        while (to < t.size() && wordly(t[to])) ++to;
    }
    const Md::Span *in(const QList<Md::Span> &spans, Md::Kind k) const
    {
        for (const Md::Span &s : spans)
            if (s.kind == k && ((from >= s.open && to <= s.close) || (from != to && from >= s.from && to <= s.to)))
                return &s;
        return nullptr;
    }
    // between an opening and an end mark with nothing in them yet
    bool empty(Md::Kind k) const
    {
        const QChar c = kMarks[k][0];
        if (from != to || from <= start || from >= t.size() || t[from] != c || t[from - 1] != c)
            return false;
        int left = 0, right = 0;
        while (from - left > start && t[from - left - 1] == c) ++left;
        while (from + right < t.size() && t[from + right] == c) ++right;
        if (left != right)
            return false;
        return k == Md::Bold ? left >= 2 : k == Md::Italic ? left % 2 == 1 : k == Md::Strike ? left == 2 : left == 1;
    }
    // "**word |**", a space typed at the end: how many spaces, if without them it is that kind
    int spaced(Md::Kind k) const
    {
        int n = 0;
        while (from == to && from - n > start && t[from - n - 1].isSpace()) ++n;
        if (!n || from >= t.size() || t[from] != kMarks[k][0])
            return 0;
        Piece p = *this;
        p.cut(from - n, n);
        const auto spans = Md::spans(p.t, start);
        const Md::Span *s = p.in(spans, k);
        return s && s->close == p.from ? n : 0;
    }
    bool has(Md::Kind k) const { return empty(k) || spaced(k) || in(Md::spans(t, start), k); }

    static QString wrapped(const QString &x, const QString &open, const QString &close)
    {
        const QString core = x.trimmed();
        if (core.isEmpty())
            return x;
        const int at = int(x.indexOf(core));
        return x.left(at) + open + core + close + x.mid(at + core.size());
    }

    void off(Md::Kind k)
    {
        const int n = int(kMarks[k].size());
        if (empty(k)) {
            cut(from, n);
            cut(from - n, n);
            return;
        }
        if (const int ws = spaced(k)) {      // the space goes behind the mark, and so does the cursor
            const QString gap = t.mid(from - ws, ws);
            t = t.left(from - ws) + t.mid(from, n) + gap + t.mid(from + n);
            from = to = from + n;
            return;
        }
        const auto spans = Md::spans(t, start);
        const Md::Span *found = in(spans, k);
        if (!found)
            return;
        const Md::Span s = *found;
        if (from == to && from == s.close && s.close > s.open) {     // at its end: go on without
            from = to = s.to;
            return;
        }
        from = qBound(s.open, from, s.close);
        to = qBound(s.open, to, s.close);
        if (from == to) {                    // the cursor somewhere in it: all of it
            cut(s.close, s.to - s.close);
            cut(s.from, s.open - s.from);
            return;
        }
        // only what is selected; what is left of it on either side keeps its marks
        const QString open = t.mid(s.from, s.open - s.from), close = t.mid(s.close, s.to - s.close);
        const QString head = wrapped(t.mid(s.open, from - s.open), open, close), tail = wrapped(t.mid(to, s.close - to), open, close);
        const QString mid = t.mid(from, to - from);
        t = t.left(s.from) + head + mid + tail + t.mid(s.to);
        from = s.from + int(head.size());
        to = from + int(mid.size());
    }

    void put(Md::Kind k)
    {
        QString m = kMarks[k];
        if (from == to) {
            t.insert(from, m + m);
            from = to = from + int(m.size());
            return;
        }
        // not across the edge of something else: all of that too
        for (bool more = true; more;) {
            more = false;
            for (const Md::Span &s : Md::spans(t, start)) {
                const bool apart = to <= s.from || from >= s.to, inside = from >= s.open && to <= s.close && s.kind != Md::Code && s.kind != Md::Address;
                if (apart || inside || (from <= s.from && to >= s.to))
                    continue;
                from = qMin(from, s.from);
                to = qMax(to, s.to);
                more = true;
            }
        }
        // what in it is that kind already joins
        for (bool more = true; more;) {
            more = false;
            for (const Md::Span &s : Md::spans(t, start))
                if (s.kind == k && s.from >= from && s.to <= to) {
                    cut(s.close, s.to - s.close);
                    cut(s.from, s.open - s.from);
                    more = true;
                    break;
                }
        }
        if (k == Md::Code)
            while (t.mid(from, to - from).contains(m))
                m += QLatin1Char('`');
        const QString pad = m.size() > 1 && k == Md::Code ? QStringLiteral(" ") : QString();
        t.insert(to, pad + m);
        t.insert(from, m + pad);
        from += int(m.size() + pad.size());
        to += int(m.size() + pad.size());
    }
};

// ---------------------------------------------------------------------------- the commands

// only what differs is replaced, so whatever stands in the line stays where it is
void Live::put(const QTextBlock &b, const QString &now)
{
    const QString was = b.text();
    if (was == now)
        return;
    int head = 0, tail = 0;
    const int most = int(qMin(was.size(), now.size()));
    while (head < most && was[head] == now[head]) ++head;
    while (tail < most - head && was[was.size() - 1 - tail] == now[now.size() - 1 - tail]) ++tail;
    QTextCursor c(b);
    c.setPosition(b.position() + head);
    c.setPosition(b.position() + int(was.size()) - tail, QTextCursor::KeepAnchor);
    c.insertText(now.mid(head, now.size() - tail - head));
}

// `change` gets a line as a Piece with the part of the selection in it; one step to undo
template<class F> QList<int> Live::eachLine(int from, int to, F change)
{
    if (!doc())
        return {};
    if (from > to)
        std::swap(from, to);
    const int first = doc()->findBlock(from).blockNumber();
    int last = doc()->findBlock(to).blockNumber();
    if (last > first && doc()->findBlockByNumber(last).position() == to)
        --last;                              // the selection ends before that line
    QList<int> sel{-1, -1};
    QTextCursor step(doc());
    step.beginEditBlock();
    for (int n = first; n <= last; ++n) {
        const QTextBlock b = doc()->findBlockByNumber(n);
        const int at = b.position();
        // (the lines after the first haven't moved relative to `to` yet: count from their own start)
        Piece p{b.text(), n == first ? from - at : 0, n == last ? qMin(to - at, int(b.text().size())) : int(b.text().size())};
        const int size = int(p.t.size());
        change(p, n - first, last > first);
        put(b, p.t);
        to += int(p.t.size()) - size;
        if (sel[0] < 0)
            sel[0] = at + p.from;
        sel[1] = at + p.to;
    }
    step.endEditBlock();
    m_soon.start();
    return sel;
}

static Md::Kind kindOf(const QString &name)
{
    return name == QLatin1String("bold") ? Md::Bold : name == QLatin1String("italic") ? Md::Italic : name == QLatin1String("strike") ? Md::Strike : Md::Code;
}

// every line of the selection with text in it has it
static bool allMarked(const QTextDocument *d, int from, int to, Md::Kind k)
{
    bool any = false;
    for (QTextBlock b = d->findBlock(from); b.isValid() && b.position() <= to; b = b.next()) {
        Piece p{b.text(), qMax(0, from - b.position()), qMin(int(b.text().size()), to - b.position())};
        p.start = Md::line(p.t).text;
        if (from != to) {
            p.trim();
            if (p.from == p.to)
                continue;
        }
        if (!p.has(k))
            return false;
        any = true;
    }
    return any;
}

QList<int> Live::mark(const QString &kind, int from, int to)
{
    if (!doc() || fenced(doc()->findBlock(from)))
        return {};
    if (from > to)
        std::swap(from, to);
    const Md::Kind k = kindOf(kind);
    const bool had = allMarked(doc(), from, to, k);
    return eachLine(from, to, [&](Piece &p, int, bool many) {
        const bool cursor = p.from == p.to && !many;
        p.start = Md::line(p.t).text;
        if (cursor)
            p.from = p.to = qMax(p.from, p.start);
        else
            p.trim();
        if (p.from == p.to && !cursor)
            return;
        if (had) {
            p.off(k);
        } else if (!p.has(k)) {
            const int at = p.from;
            if (cursor) p.word();
            const int start = p.from;
            const bool word = cursor && p.from != p.to;
            p.put(k);
            if (word) p.from = p.to = p.from + at - start;   // the cursor stays in its word
        }
    });
}

QList<int> Live::link(int from, int to)
{
    static const QRegularExpression address(QStringLiteral("^(?:[a-z][a-z0-9+.-]*:|www\\.)\\S+$"), QRegularExpression::CaseInsensitiveOption);
    if (!doc() || fenced(doc()->findBlock(from)))
        return {};
    if (from > to)
        std::swap(from, to);
    to = qMin(to, doc()->findBlock(from).position() + doc()->findBlock(from).length() - 1);    // a link is on one line
    return eachLine(from, to, [&](Piece &p, int, bool) {
        p.start = Md::line(p.t).text;
        p.from = qMax(p.from, p.start);
        p.to = qMax(p.from, p.to);
        const auto spans = Md::spans(p.t, p.start);
        for (const Md::Span &s : spans)
            if (s.kind == Md::Link && p.from >= s.from && p.to <= s.to) {
                p.cut(s.close, s.to - s.close);
                p.cut(s.from, 1);
                return;
            }
        if (p.from != p.to) p.trim(); else p.word();
        const QString text = p.t.mid(p.from, p.to - p.from);
        if (address.match(text).hasMatch()) {        // the address is there: ask for the name
            p.t.replace(p.from, text.size(), QStringLiteral("[](") + text + QLatin1Char(')'));
            p.from = p.to = p.from + 1;
            return;
        }
        p.t.replace(p.from, text.size(), QLatin1Char('[') + text + QStringLiteral("](url)"));
        if (text.isEmpty()) {
            p.from = p.to = p.from + 1;
        } else {
            p.from += int(text.size()) + 3;
            p.to = p.from + 3;
        }
    });
}

QList<int> Live::heading(int level, int from, int to)
{
    if (!doc() || fenced(doc()->findBlock(from)))
        return {};
    if (Md::line(doc()->findBlock(qMin(from, to)).text()).heading == level)
        level = 0;
    return eachLine(from, to, [&](Piece &p, int, bool many) {
        const Md::Line l = Md::line(p.t);
        if (many && p.t.trimmed().isEmpty())
            return;
        p.cut(l.quote, l.text - l.quote);
        if (!level)
            return;
        const QString m = QString(level, QLatin1Char('#')) + QLatin1Char(' ');
        p.t.insert(l.quote, m);
        p.from += int(m.size());
        p.to += int(m.size());
    });
}

QList<int> Live::list(const QString &kind, int from, int to)
{
    if (!doc() || fenced(doc()->findBlock(from)))
        return {};
    if (from > to)
        std::swap(from, to);
    const Md::Line::List want = kind == QLatin1String("number") ? Md::Line::Number : kind == QLatin1String("task") ? Md::Line::Task : Md::Line::Bullet;
    bool all = true;
    for (QTextBlock b = doc()->findBlock(from); b.isValid() && (b.position() < to || b.contains(from)); b = b.next())
        if (!b.text().trimmed().isEmpty() || from == to)
            all = all && Md::line(b.text()).list == want;
    int n = 0;
    return eachLine(from, to, [&](Piece &p, int, bool many) {
        const Md::Line l = Md::line(p.t);
        if (many && p.t.trimmed().isEmpty())
            return;
        if (l.rule)
            return;
        p.cut(l.mark, l.text - l.mark);
        if (all)
            return;
        const QString m = want == Md::Line::Number ? QString::number(++n) + QStringLiteral(". ") : want == Md::Line::Task ? QStringLiteral("- [ ] ") : QStringLiteral("- ");
        p.t.insert(l.mark, m);
        p.from += int(m.size());
        p.to += int(m.size());
    });
}

QList<int> Live::quote(int from, int to)
{
    if (!doc() || fenced(doc()->findBlock(from)))
        return {};
    const bool had = Md::line(doc()->findBlock(qMin(from, to)).text()).quote;
    return eachLine(from, to, [&](Piece &p, int, bool) {
        const Md::Line l = Md::line(p.t);
        if (had) {
            p.cut(0, l.quote);
        } else if (!l.quote) {
            p.t.insert(0, QStringLiteral("> "));
            p.from += 2;
            p.to += 2;
        }
    });
}

QList<int> Live::fence(int from, int to)
{
    if (!doc())
        return {};
    if (from > to)
        std::swap(from, to);
    QTextBlock a = doc()->findBlock(from), b = doc()->findBlock(to);
    if (b != a && b.position() == to)
        b = b.previous();
    QTextCursor c(doc());
    if (fenced(a)) {                         // in one: its two lines go
        QTextBlock top = a, end = a;
        if (!qMax(0, a.userState()))
            top = a.previous();              // on its last line
        while (qMax(0, top.previous().userState())) top = top.previous();
        end = top.next();
        while (end.isValid() && qMax(0, end.userState())) end = end.next();
        QTextCursor keep(doc());
        keep.setPosition(from);
        c.beginEditBlock();
        for (QTextBlock x : {end, top})
            if (x.isValid()) {
                c.setPosition(x.position());
                c.movePosition(QTextCursor::EndOfBlock, QTextCursor::KeepAnchor);
                c.removeSelectedText();
                if (x.next().isValid()) c.deleteChar(); else c.deletePreviousChar();
            }
        c.endEditBlock();
        m_soon.start();
        return {keep.position(), keep.position()};
    }
    // longer than any fence in what goes into it
    QString mark = QStringLiteral("```");
    for (QTextBlock x = a; x.isValid() && x.position() <= b.position(); x = x.next())
        while (x.text().contains(mark))
            mark += QLatin1Char('`');
    c.beginEditBlock();
    c.setPosition(b.position() + b.length() - 1);
    c.insertText(QLatin1Char('\n') + mark);
    c.setPosition(a.position());
    c.insertText(mark + QLatin1Char('\n'));
    c.endEditBlock();
    m_soon.start();
    return {from + int(mark.size()) + 1, to + int(mark.size()) + 1};
}

QList<int> Live::newLine(int at)
{
    const QTextBlock b = doc() ? doc()->findBlock(at) : QTextBlock();
    if (!b.isValid() || fenced(b))
        return {};
    const QString t = b.text();
    const Md::Line l = Md::line(t);
    const int in = at - b.position();
    if ((!l.list && !l.quote) || in < l.text || l.rule)
        return {};
    QTextCursor c(doc());
    if (t.mid(l.text).trimmed().isEmpty()) {         // an empty item ends the list, or goes one level out
        QString now = t.left(l.list ? l.quote : 0);
        if (l.list && l.indent)
            now += t.mid(l.quote, qMax(0, l.indent - (t[l.quote] == QLatin1Char('\t') ? 1 : 2))) + t.mid(l.mark);
        c.beginEditBlock();
        put(b, now);
        c.endEditBlock();
        return {b.position() + int(now.size()), b.position() + int(now.size())};
    }
    QString lead = t.left(l.text);
    if (l.list == Md::Line::Number)
        lead.replace(l.mark, QString::number(l.number).size(), QString::number(l.number + 1));
    else if (l.list == Md::Line::Task)
        lead[l.box + 1] = QLatin1Char(' ');
    c.setPosition(at);
    c.insertText(QLatin1Char('\n') + lead);
    return {c.position(), c.position()};
}

QList<int> Live::indent(int from, int to, bool out)
{
    const QTextBlock b = doc() ? doc()->findBlock(qMin(from, to)) : QTextBlock();
    if (!b.isValid() || fenced(b) || !Md::line(b.text()).list)
        return {};
    return eachLine(from, to, [&](Piece &p, int, bool) {
        const Md::Line l = Md::line(p.t);
        if (!l.list)
            return;
        const int step = l.list == Md::Line::Number ? 3 : 2;    // under the text of the item above
        if (out) {
            int n = 0;
            if (l.indent && p.t[l.quote] == QLatin1Char('\t')) n = 1;
            else while (n < step && n < l.indent && p.t[l.quote + n] == QLatin1Char(' ')) ++n;
            p.cut(l.quote, n);
        } else {
            p.t.insert(l.quote, QString(step, QLatin1Char(' ')));
            p.from += step;
            p.to += step;
        }
    });
}

QList<int> Live::tick(int at)
{
    const QTextBlock b = doc() ? doc()->findBlock(at) : QTextBlock();
    if (!m_on || !b.isValid() || fenced(b))
        return {};
    QString t = b.text();
    const Md::Line l = Md::line(t);
    const int in = at - b.position();
    if (l.list != Md::Line::Task || in < l.box || in > l.box + 2)
        return {};
    t[l.box + 1] = QLatin1Char(l.done ? ' ' : 'x');
    put(b, t);
    return {b.position() + int(t.size()), b.position() + int(t.size())};
}

QString Live::linkAt(int at) const
{
    const QTextBlock b = doc() ? doc()->findBlock(at) : QTextBlock();
    if (!m_on || !b.isValid() || fenced(b))
        return {};
    const QString t = b.text();
    const int in = at - b.position();
    for (const Md::Span &s : Md::spans(t, Md::line(t).text)) {
        if (in < s.from || in >= s.to)
            continue;
        if (s.kind == Md::Address)
            return t.mid(s.open, s.close - s.open);
        if (s.kind == Md::Link || s.kind == Md::Image) {
            static const QRegularExpression title(QStringLiteral("\\s+[\"'(].*$"));
            QString a = t.mid(s.close + 2, s.to - s.close - 3).trimmed().remove(title);
            if (a.startsWith(QLatin1Char('<')) && a.endsWith(QLatin1Char('>')))
                a = a.mid(1, a.size() - 2);
            return a;
        }
    }
    return {};
}

// which line shows its marks, and what the buttons say
void Live::look()
{
    if (!doc())
        return;
    const QTextBlock b = doc()->findBlock(qBound(0, m_cursor, doc()->characterCount() - 1));
    if (b.blockNumber() != m_open) {
        const QTextBlock was = doc()->findBlockByNumber(m_open);
        m_open = b.blockNumber();
        if (document()) {
            if (was.isValid())
                rehighlightBlock(was);
            rehighlightBlock(b);
        }
    }
    QVariantMap now;
    if (m_on) {
        const int from = qBound(0, qMin(m_from, m_to), doc()->characterCount() - 1), to = qBound(0, qMax(m_from, m_to), doc()->characterCount() - 1);
        const bool code = fenced(b);
        const Md::Line l = code ? Md::Line() : Md::line(doc()->findBlock(from).text());
        static const char *names[] = {"bold", "italic", "strike", "code"};
        // (a selection of the whole of a long text is not read for it)
        for (int k = 0; k < 4; ++k)
            now[QLatin1String(names[k])] = !code && to - from < 20000 && allMarked(doc(), from, to, Md::Kind(k));
        const QTextBlock first = doc()->findBlock(from);
        Piece p{first.text(), from - first.position(), qMin(to - first.position(), int(first.text().size()))};
        now[QStringLiteral("link")] = !code && p.in(Md::spans(p.t, l.text), Md::Link) != nullptr;
        now[QStringLiteral("heading")] = l.heading;
        now[QStringLiteral("quote")] = l.quote > 0;
        now[QStringLiteral("list")] = QStringList{QString(), QStringLiteral("bullet"), QStringLiteral("number"), QStringLiteral("task")}[l.list];
        now[QStringLiteral("fence")] = code;
    }
    if (now != m_at) {
        m_at = now;
        emit atChanged();
    }
}

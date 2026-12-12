#include "markdownwriter.h"
#include "mathrender.h"

#include <QRegularExpression>
#include <QTextBlock>
#include <QTextDocument>
#include <QTextFrame>
#include <QTextList>
#include <QTextTable>

namespace {

struct Style {
    bool bold = false, italic = false, strike = false, code = false;
    bool operator==(const Style &o) const
    {
        return bold == o.bold && italic == o.italic && strike == o.strike && code == o.code;
    }
};

Style styleOf(const QTextCharFormat &f, bool plainWeight = false)
{
    Style s;
    s.code = f.fontFixedPitch();
    s.bold = !s.code && !plainWeight && f.fontWeight() >= QFont::DemiBold;
    s.italic = !s.code && f.fontItalic();
    s.strike = !s.code && f.fontStrikeOut();
    return s;
}

QString escape(const QString &t)
{
    QString out;
    out.reserve(t.size());
    for (int i = 0; i < t.size(); ++i) {
        const QChar c = t[i];
        if (c == QLatin1Char('\\') || c == QLatin1Char('*') || c == QLatin1Char('`') || c == QLatin1Char('[')
            || c == QLatin1Char(']')) {
            out += QLatin1Char('\\');
        } else if (c == QLatin1Char('_')) {
            // snake_case stays readable: only escape underscores that could start/end emphasis
            const bool before = i > 0 && t[i - 1].isLetterOrNumber();
            const bool after = i + 1 < t.size() && t[i + 1].isLetterOrNumber();
            if (!(before && after))
                out += QLatin1Char('\\');
        }
        out += c;
    }
    return out;
}

// escaped, except inside $math$ (the source of the formula being edited), which TeX reads as is
QString escapeText(const QString &t)
{
    const QList<Math::Span> spans = Math::find(t);
    if (spans.isEmpty())
        return escape(t);
    QString out;
    int at = 0;
    for (const Math::Span &m : spans) {
        out += escape(t.mid(at, m.start - at)) + t.mid(m.start, m.length);
        at = m.start + m.length;
    }
    return out + escape(t.mid(at));
}

QString codeSpan(const QString &t)
{
    const QString fence = t.contains(QLatin1Char('`')) ? QStringLiteral("``") : QStringLiteral("`");
    const QString pad = t.startsWith(QLatin1Char('`')) || t.endsWith(QLatin1Char('`')) ? QStringLiteral(" ") : QString();
    return fence + pad + t + pad + fence;
}

// inline runs of one block (or one table cell's blocks), with emphasis opened and closed only
// where it changes, and whitespace kept outside the markers
QString inlineText(const QTextBlock &block, bool plainWeight = false)
{
    struct Run { QString text; QTextCharFormat fmt; };
    QList<Run> runs;
    for (auto it = block.begin(); !it.atEnd(); ++it) {
        const QTextFragment f = it.fragment();
        if (f.isValid())
            runs.append({f.text(), f.charFormat()});
    }

    QString out, pendingSpace;
    QStringList open;                        // markers currently open, in order
    Style cur;
    auto closeAll = [&] {
        for (int i = open.size() - 1; i >= 0; --i)
            out += open[i];
        open.clear();
        cur = Style();
    };

    for (int r = 0; r < runs.size(); ++r) {
        const QTextCharFormat fmt = runs[r].fmt;
        QString text = runs[r].text;
        text.replace(QChar::LineSeparator, QStringLiteral("\\\n"));
        text.replace(QChar(0x2029), QStringLiteral(" "));

        if (fmt.hasProperty(Math::Pad))                      // layout only, never written
            continue;
        if (fmt.isImageFormat()) {
            closeAll();
            out += pendingSpace;
            pendingSpace.clear();
            if (fmt.hasProperty(Math::Tex)) {                 // a rendered formula: its source
                const QString tex = fmt.stringProperty(Math::Tex);
                const bool display = fmt.boolProperty(Math::Display);
                // one char per object: several formulas side by side share a run
                for (int k = 0; k < text.size(); ++k)
                    out += display && runs.size() <= 3 && text.size() == 1
                               ? QStringLiteral("$$\n") + tex + QStringLiteral("\n$$")
                               : Math::source(tex, display);
            } else {
                out += QStringLiteral("![](") + fmt.toImageFormat().name() + QLatin1Char(')');
            }
            continue;
        }
        if (fmt.isAnchor()) {
            // gather every run of the same link into one [text](href)
            const QString href = fmt.anchorHref();
            QString label;
            while (r < runs.size() && runs[r].fmt.isAnchor() && runs[r].fmt.anchorHref() == href) {
                const Style s = styleOf(runs[r].fmt, plainWeight);
                QString t = s.code ? codeSpan(runs[r].text) : escape(runs[r].text);
                if (s.bold) t = QStringLiteral("**") + t + QStringLiteral("**");
                if (s.italic) t = QLatin1Char('*') + t + QLatin1Char('*');
                label += t;
                ++r;
            }
            --r;
            closeAll();
            out += pendingSpace;
            pendingSpace.clear();
            out += QLatin1Char('[') + label + QStringLiteral("](") + href + QLatin1Char(')');
            continue;
        }

        const Style want = styleOf(fmt, plainWeight);
        int lead = 0;
        while (lead < text.size() && text[lead].isSpace()) ++lead;
        int trail = 0;
        while (trail < text.size() - lead && text[text.size() - 1 - trail].isSpace()) ++trail;
        const QString core = text.mid(lead, text.size() - lead - trail);
        if (core.isEmpty()) {                 // whitespace only: keep it between markers
            pendingSpace += text;
            continue;
        }
        if (!(want == cur)) {
            closeAll();
            out += pendingSpace + text.left(lead);
            pendingSpace.clear();
            if (want.code) {
                out += codeSpan(core);
                pendingSpace = text.right(trail);
                continue;
            }
            if (want.bold) open << QStringLiteral("**");
            if (want.italic) open << QStringLiteral("*");
            if (want.strike) open << QStringLiteral("~~");
            for (const QString &m : std::as_const(open)) out += m;
            cur = want;
        } else {
            out += pendingSpace + text.left(lead);
            pendingSpace.clear();
        }
        out += want.code ? codeSpan(core) : escapeText(core);
        pendingSpace = text.right(trail);
    }
    closeAll();
    return out + pendingSpace.trimmed();
}

enum class Kind { Paragraph, Heading, List, Quote, Code, Rule, Table, Empty };

struct Writer {
    QString out;
    Kind last = Kind::Empty;
    const QTextList *lastList = nullptr;
    QString lastFenceLang;

    void separate(Kind k)
    {
        if (out.isEmpty())
            return;
        const bool tight = (k == Kind::List && last == Kind::List) || (k == Kind::Quote && last == Kind::Quote)
                           || (k == Kind::Code && last == Kind::Code);
        if (k == Kind::Quote && last == Kind::Quote)
            out += QStringLiteral(">\n");
        else if (!tight)
            out += QLatin1Char('\n');
    }

    void closeFence()
    {
        if (last == Kind::Code)
            out += QStringLiteral("```\n");
    }

    void block(const QTextBlock &b)
    {
        const QTextBlockFormat bf = b.blockFormat();
        const bool code = bf.hasProperty(QTextFormat::BlockCodeFence) || bf.nonBreakableLines()
                          || !bf.stringProperty(QTextFormat::BlockCodeLanguage).isEmpty();
        if (code) {
            const QString lang = bf.stringProperty(QTextFormat::BlockCodeLanguage);
            if (last != Kind::Code) {
                separate(Kind::Code);
                out += QStringLiteral("```") + lang + QLatin1Char('\n');
            }
            QString raw = b.text();
            raw.replace(QChar::LineSeparator, QLatin1Char('\n'));
            out += raw + QLatin1Char('\n');
            last = Kind::Code;
            return;
        }
        closeFence();

        if (bf.hasProperty(QTextFormat::BlockTrailingHorizontalRulerWidth)) {
            if (last != Kind::Code) separate(Kind::Rule);
            else out += QLatin1Char('\n');
            out += QStringLiteral("---\n");
            last = Kind::Rule;
            return;
        }

        const QString text = inlineText(b, bf.headingLevel() > 0);
        if (text.trimmed().isEmpty() && !b.textList()) {
            if (last == Kind::Code) last = Kind::Empty;
            return;                           // blank lines are separators, not content
        }

        if (const int h = bf.headingLevel()) {
            separateAfterCode(Kind::Heading);
            out += QString(h, QLatin1Char('#')) + QLatin1Char(' ') + text + QLatin1Char('\n');
            last = Kind::Heading;
        } else if (QTextList *l = b.textList()) {
            if (last == Kind::List && lastList && lastList != l && l->format().indent() <= lastList->format().indent())
                out += QLatin1Char('\n');
            separateAfterCode(Kind::List);
            lastList = l;
            const QTextListFormat lf = l->format();
            const int depth = qMax(0, lf.indent() - 1);
            const bool numbered = lf.style() == QTextListFormat::ListDecimal
                                  || lf.style() == QTextListFormat::ListLowerAlpha
                                  || lf.style() == QTextListFormat::ListUpperAlpha;
            QString marker = numbered ? QString::number(l->itemNumber(b) + 1) + QStringLiteral(". ")
                                      : QStringLiteral("- ");
            if (bf.marker() == QTextBlockFormat::MarkerType::Checked) marker += QStringLiteral("[x] ");
            else if (bf.marker() == QTextBlockFormat::MarkerType::Unchecked) marker += QStringLiteral("[ ] ");
            out += QString(depth * 4, QLatin1Char(' ')) + marker + text + QLatin1Char('\n');
            last = Kind::List;
        } else if (bf.intProperty(QTextFormat::BlockQuoteLevel) > 0) {
            separateAfterCode(Kind::Quote);
            const QString prefix = QString(bf.intProperty(QTextFormat::BlockQuoteLevel), QLatin1Char('>')) + QLatin1Char(' ');
            out += prefix + QString(text).replace(QLatin1Char('\n'), QLatin1Char('\n') + prefix) + QLatin1Char('\n');
            last = Kind::Quote;
        } else {
            separateAfterCode(Kind::Paragraph);
            out += text + QLatin1Char('\n');
            last = Kind::Paragraph;
        }
    }

    void separateAfterCode(Kind k)
    {
        if (last == Kind::Code) {
            out += QLatin1Char('\n');
            last = Kind::Empty;
            return;
        }
        separate(k);
    }

    void table(QTextTable *t)
    {
        closeFence();
        separate(Kind::Table);
        auto cell = [&](int r, int c) {
            const QTextTableCell cl = t->cellAt(r, c);
            QStringList parts;
            for (auto it = cl.begin(); !it.atEnd(); ++it)
                if (it.currentBlock().isValid() && !it.currentBlock().text().trimmed().isEmpty())
                    parts << inlineText(it.currentBlock(), r == 0);
            QString s = parts.join(QLatin1Char(' '));
            s.replace(QLatin1Char('|'), QStringLiteral("\\|"));
            return s.trimmed();
        };
        for (int r = 0; r < t->rows(); ++r) {
            QStringList cells;
            for (int c = 0; c < t->columns(); ++c)
                cells << cell(r, c);
            out += QStringLiteral("| ") + cells.join(QStringLiteral(" | ")) + QStringLiteral(" |\n");
            if (r == 0) {
                QStringList sep;
                for (int c = 0; c < t->columns(); ++c)
                    sep << QStringLiteral("---");
                out += QStringLiteral("| ") + sep.join(QStringLiteral(" | ")) + QStringLiteral(" |\n");
            }
        }
        last = Kind::Table;
    }

    void frame(QTextFrame *f)
    {
        for (auto it = f->begin(); !it.atEnd(); ++it) {
            if (QTextFrame *child = it.currentFrame()) {
                if (auto *t = qobject_cast<QTextTable *>(child))
                    table(t);
                else
                    frame(child);
            } else if (it.currentBlock().isValid()) {
                block(it.currentBlock());
            }
        }
    }
};

} // namespace

QString toMarkdown(const QTextDocument *doc)
{
    if (!doc)
        return {};
    Writer w;
    w.frame(doc->rootFrame());
    w.closeFence();
    QString out = w.out;
    while (out.endsWith(QStringLiteral("\n\n")))
        out.chop(1);
    if (!out.isEmpty() && !out.endsWith(QLatin1Char('\n')))
        out += QLatin1Char('\n');
    return out;
}

#include "preview.h"

#include <QFontMetrics>
#include <QImageReader>
#include <QRegularExpression>
#include <QTextCursor>
#include <QTextDocument>
#include <QTextFrame>
#include <QTextList>
#include <QTextTable>

static const auto kDialect = QTextDocument::MarkdownDialectGitHub;
static const QString kMono = QStringLiteral("Maple Mono");

// characters of a block that math may not claim: code spans, links, images
static QList<bool> mathBlocked(const QTextBlock &b)
{
    QList<bool> blocked(b.length(), false);
    for (auto it = b.begin(); !it.atEnd(); ++it) {
        const QTextFragment f = it.fragment();
        const QTextCharFormat cf = f.charFormat();
        if (f.isValid() && (cf.fontFixedPitch() || cf.isAnchor() || cf.isImageFormat()))
            for (int k = f.position() - b.position(); k < f.position() - b.position() + f.length(); ++k)
                blocked[k] = true;
    }
    return blocked;
}

// ---------------------------------------------------------------------------- Decorator

void Decorator::highlightBlock(const QString &)
{
    const QTextBlock b = currentBlock();
    const QTextBlockFormat bf = b.blockFormat();
    const bool fence = bf.hasProperty(QTextFormat::BlockCodeFence) || bf.nonBreakableLines();

    QColor fg = text;
    if (bf.headingLevel()) fg = heading;
    else if (bf.intProperty(QTextFormat::BlockQuoteLevel) > 0) fg = muted;
    else if (bf.marker() == QTextBlockFormat::MarkerType::Checked) fg = faint;

    int n = 0;
    for (auto it = b.begin(); !it.atEnd(); ++it, ++n) {
        const QTextFragment frag = it.fragment();
        if (!frag.isValid())
            continue;
        const QTextCharFormat cf = frag.charFormat();
        QTextCharFormat f;
        f.setProperty(QTextFormat::UserProperty + 1, n);    // keeps ranges from merging
        f.setForeground(fg);
        // drawn weights start at SemiBold: body SemiBold, **bold** and headings ExtraBold (Bold is
        // too close to SemiBold to read as emphasis)
        f.setFontWeight(cf.fontWeight() >= QFont::DemiBold ? QFont::ExtraBold : QFont::DemiBold);
        if (fence || cf.fontFixedPitch())
            f.setFontFamilies({kMono});   // the reader gives code the system "fixed" font
        if (fence) {
            f.setBackground(well);
        } else if (cf.isAnchor()) {
            f.setForeground(accent);
            f.setFontUnderline(true);
            f.setUnderlineColor(accent);
        } else if (cf.fontFixedPitch()) {
            f.setForeground(code);
            f.setBackground(well);
        }
        if (bf.marker() == QTextBlockFormat::MarkerType::Checked)
            f.setFontStrikeOut(true);
        if (cf.fontStrikeOut() || bf.marker() == QTextBlockFormat::MarkerType::Checked)
            f.setUnderlineColor(accent);    // Qt Quick draws every decoration line in this colour
        setFormat(frag.position() - b.position(), frag.length(), f);
    }
    if (!fence) {                                   // $math$ TeX hasn't drawn (yet)
        for (const Math::Span &m : Math::find(b.text(), mathBlocked(b))) {
            QTextCharFormat f;
            f.setForeground(accent);
            setFormat(m.start, m.length, f);
        }
    }
}

Preview::Preview(QObject *parent) : QObject(parent)
{
    connect(&m_math, &MathRenderer::ready, this, &Preview::drawAllMath);
}

QTextDocument *Preview::doc() const
{
    return m_document ? m_document->textDocument() : nullptr;
}

void Preview::setDocument(QQuickTextDocument *document)
{
    if (document == m_document)
        return;
    m_document = document;
    if (QTextDocument *d = doc()) {
        m_decorator = new Decorator(d);
        d->setDocumentMargin(0);
        d->setUndoRedoEnabled(false);
        setColors(m_colors);
    }
    emit documentChanged();
}

void Preview::setColors(const QVariantMap &c)
{
    m_colors = c;
    if (m_decorator) {
        auto col = [&](const char *k) { return c.value(QString::fromLatin1(k)).value<QColor>(); };
        m_decorator->text = col("text");
        m_decorator->heading = col("heading");
        m_decorator->muted = col("muted");
        m_decorator->faint = col("faint");
        m_decorator->accent = col("accent");
        m_decorator->code = col("code");
        m_decorator->well = col("well");
    }
    m_bodyPx = qMax(1, c.value(QStringLiteral("size"), 14).toInt());
    render();
    emit colorsChanged();
}

void Preview::show(const QString &markdown, const QUrl &folder)
{
    m_markdown = markdown;
    m_folder = folder;
    render();
}

int Preview::headingPx(int level) const
{
    static const int sizes[] = {14, 28, 21, 17, 15, 14, 14};
    return qRound(sizes[qBound(0, level, 6)] * m_bodyPx / 14.0);
}

// what the text area itself must lay out: heading size and weight, and air around paragraphs
void Preview::styleBlock(const QTextBlock &b)
{
    const int level = b.blockFormat().headingLevel();
    // per fragment, so bold/italic/code/links inside the block keep their own format; the
    // importer's FontSizeAdjustment has to go, or it overrides the pixel size
    QList<QPair<int, int>> ranges;
    for (auto it = b.begin(); !it.atEnd(); ++it)
        if (it.fragment().isValid())
            ranges.append({it.fragment().position(), it.fragment().length()});
    for (const auto &r : ranges) {
        QTextCursor s(doc());
        s.setPosition(r.first);
        s.setPosition(r.first + r.second, QTextCursor::KeepAnchor);
        QTextCharFormat f = s.charFormat();
        QTextCursor probe(doc());
        probe.setPosition(r.first + 1);
        f = probe.charFormat();
        f.clearProperty(QTextFormat::FontSizeAdjustment);
        f.clearProperty(QTextFormat::FontPointSize);
        f.setProperty(QTextFormat::FontPixelSize, headingPx(level));
        if (level)
            f.setFontWeight(QFont::ExtraBold);
        s.setCharFormat(f);
    }
    if (ranges.isEmpty()) {                        // an empty line has a height too
        QTextCursor s(b);
        QTextCharFormat f;
        f.setProperty(QTextFormat::FontPixelSize, headingPx(level));
        f.setFontWeight(level ? QFont::ExtraBold : QFont::Normal);
        s.setBlockCharFormat(f);
    }
    QTextCursor s(b);
    QTextBlockFormat bf;
    const bool listItem = b.textList() != nullptr;
    bf.setTopMargin(level ? (level <= 2 ? 22 : 14) : 0);
    bf.setBottomMargin(s.currentTable() ? 0 : listItem ? 4 : level ? 8 : 12);
    bf.setLineHeight(level || s.currentTable() ? 115 : 150, QTextBlockFormat::ProportionalHeight);
    s.mergeBlockFormat(bf);
}

// Qt's markdown reader would take _ and * inside $…$ for emphasis: lift every formula out (code,
// fenced or `inline`, keeps its dollars), import, put the sources back and draw them.
void Preview::render()
{
    QTextDocument *d = doc();
    if (!d)
        return;
    const QString &md = m_markdown;
    QList<bool> code(md.size(), false);
    bool inFence = false;
    QString fence;
    for (int pos = 0; pos <= md.size();) {
        int end = md.indexOf(QLatin1Char('\n'), pos);
        if (end < 0) end = md.size();
        const QString line = md.mid(pos, end - pos).trimmed();
        const bool marker = line.startsWith(QStringLiteral("```")) || line.startsWith(QStringLiteral("~~~"));
        if (inFence || marker)
            for (int k = pos; k < end; ++k) code[k] = true;
        if (marker) {
            if (!inFence) { inFence = true; fence = line.left(3); }
            else if (line.startsWith(fence)) inFence = false;
        }
        pos = end + 1;
    }
    for (int i = 0; i < md.size();) {                       // `code spans`
        if (code[i] || md[i] != QLatin1Char('`')) { ++i; continue; }
        int run = 0;
        while (i + run < md.size() && md[i + run] == QLatin1Char('`')) ++run;
        const int close = md.indexOf(QString(run, QLatin1Char('`')), i + run);
        if (close < 0) { i += run; continue; }
        for (int k = i; k < close + run; ++k) code[k] = true;
        i = close + run;
    }

    const QList<Math::Span> spans = Math::find(md, code);
    QStringList math;
    QString out = md;
    for (const Math::Span &m : spans)
        math.append(Math::source(QString(m.tex).replace(QLatin1Char('\n'), QLatin1Char(' ')), m.display));
    for (int i = spans.size() - 1; i >= 0; --i)
        out.replace(spans[i].start, spans[i].length, QChar(0xE000) + QString::number(i) + QChar(0xE001));
    d->setBaseUrl(QUrl(m_folder.toString() + QLatin1Char('/')));
    d->setMarkdown(out, kDialect);

    for (QTextBlock b = d->begin(); b.isValid(); b = b.next())
        styleBlock(b);
    const QColor line = m_colors.value(QStringLiteral("line")).value<QColor>();
    for (QTextFrame *f : d->rootFrame()->childFrames()) {
        if (auto *t = qobject_cast<QTextTable *>(f)) {
            QTextTableFormat tf = t->format();
            tf.setBorder(1);
            tf.setBorderStyle(QTextFrameFormat::BorderStyle_Solid);
            tf.setBorderBrush(line);
            tf.setBorderCollapse(true);
            tf.setCellSpacing(0);
            tf.setCellPadding(6);
            tf.setBottomMargin(12);
            t->setFormat(tf);
        }
    }
    if (!math.isEmpty()) {
        static const QRegularExpression ph(QStringLiteral("\\x{E000}(\\d+)\\x{E001}"));
        for (QTextBlock b = d->begin(); b.isValid(); b = b.next()) {
            const QString t = b.text();
            auto all = ph.globalMatch(t);
            QList<QRegularExpressionMatch> hits;
            while (all.hasNext()) hits.append(all.next());
            for (int i = hits.size() - 1; i >= 0; --i) {
                QTextCursor c(d);
                c.setPosition(b.position() + hits[i].capturedStart());
                c.setPosition(b.position() + hits[i].capturedEnd(), QTextCursor::KeepAnchor);
                c.insertText(math.value(hits[i].captured(1).toInt()));
            }
        }
    }
    drawAllMath();
    fitImages();
}

MathRenderer::Style Preview::mathStyle(const QTextBlock &b) const
{
    MathRenderer::Style st;
    st.color = m_colors.value(QStringLiteral("text")).value<QColor>();
    st.px = headingPx(b.blockFormat().headingLevel());
    QFont f(kMono);
    f.setPixelSize(st.px);
    st.descent = QFontMetrics(f).descent();
    return st;
}

void Preview::drawMath(const QTextBlock &b)
{
    QTextDocument *d = doc();
    if (!d || !b.isValid() || b.blockFormat().hasProperty(QTextFormat::BlockCodeFence) || b.blockFormat().nonBreakableLines())
        return;
    const QString text = b.text();
    if (!text.contains(QLatin1Char('$')))
        return;
    const QList<Math::Span> spans = Math::find(text, mathBlocked(b));
    const MathRenderer::Style st = mathStyle(b);
    for (int i = spans.size() - 1; i >= 0; --i) {
        const Math::Span &m = spans[i];
        const QImage img = m_math.get(m.tex, m.display, st);
        if (img.isNull())
            continue;                                         // not rendered yet, or TeX failed
        const QString name = QStringLiteral("math:") + MathRenderer::key(m.tex, m.display, st);
        d->addResource(QTextDocument::ImageResource, QUrl(name), img);
        QTextImageFormat f;
        f.setName(name);
        f.setWidth(qreal(img.width()) / MathRenderer::Scale);
        f.setHeight(qreal(img.height()) / MathRenderer::Scale);
        f.setVerticalAlignment(img.text(QStringLiteral("align")) == QStringLiteral("middle")
                                   ? QTextCharFormat::AlignMiddle : QTextCharFormat::AlignBaseline);
        f.setProperty(Math::Tex, m.tex);
        f.setProperty(Math::Display, m.display);
        QTextCursor c(d);
        c.setPosition(b.position() + m.start);
        c.setPosition(b.position() + m.start + m.length, QTextCursor::KeepAnchor);
        c.insertText(QString(QChar::ObjectReplacementCharacter), f);
        // a formula alone on its line is a display: centred, with a pad so Qt Quick centres it
        if (m.display && text.trimmed() == text.mid(m.start, m.length)) {
            QTextBlockFormat bf;
            bf.setAlignment(Qt::AlignHCenter);
            bf.setProperty(Math::Display, true);
            c.mergeBlockFormat(bf);
            QTextCharFormat pad;
            pad.setProperty(Math::Pad, true);
            c.insertText(QString(QChar(0x00A0)), pad);       // one each side keeps it centred
            c.setPosition(b.position() + m.start);
            c.insertText(QString(QChar(0x00A0)), pad);
        }
    }
}

void Preview::drawAllMath()
{
    if (QTextDocument *d = doc())
        for (QTextBlock b = d->begin(); b.isValid(); b = b.next())
            drawMath(b);
}

// Pictures fill the text column: wider ones shrink, smaller ones grow (pictures in tables keep
// their size). The size goes on the image format: Qt Quick keeps the first size it saw of the
// picture itself.
void Preview::fitImages()
{
    QTextDocument *d = doc();
    if (!d || d->textWidth() <= 0)
        return;
    struct Fit { int pos, len; qreal w, h; };
    QList<Fit> fits;
    for (QTextBlock b = d->begin(); b.isValid(); b = b.next()) {
        if (QTextCursor(b).currentTable())
            continue;
        qreal indent = b.blockFormat().leftMargin() + b.blockFormat().indent() * d->indentWidth();
        if (QTextList *l = b.textList())
            indent += l->format().indent() * d->indentWidth();
        const qreal width = qFloor(d->textWidth() - indent);
        if (width <= 0)
            continue;
        for (auto it = b.begin(); !it.atEnd(); ++it) {
            const QTextFragment frag = it.fragment();
            if (!frag.isValid() || !frag.charFormat().isImageFormat())
                continue;
            const QTextImageFormat f = frag.charFormat().toImageFormat();
            if (f.hasProperty(Math::Tex) || qFuzzyCompare(f.width(), width))
                continue;
            const QUrl url = d->baseUrl().resolved(QUrl(f.name()));
            if (!url.isLocalFile())
                continue;
            auto size = m_pictures.find(url.toLocalFile());
            if (size == m_pictures.end())
                size = m_pictures.insert(url.toLocalFile(), QImageReader(url.toLocalFile()).size());
            if (size->isEmpty())
                continue;
            fits.append({frag.position(), frag.length(), width, width * size->height() / size->width()});
        }
    }
    if (fits.isEmpty())
        return;
    QTextCursor c(d);
    c.beginEditBlock();
    for (const Fit &fit : std::as_const(fits)) {
        c.setPosition(fit.pos);
        c.setPosition(fit.pos + fit.len, QTextCursor::KeepAnchor);
        QTextImageFormat f;
        f.setWidth(fit.w);
        f.setHeight(fit.h);
        c.mergeCharFormat(f);
    }
    c.endEditBlock();
}

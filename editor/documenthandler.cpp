#include "documenthandler.h"
#include "markdownwriter.h"

#include <QAbstractTextDocumentLayout>
#include <QDir>
#include <QFontMetrics>
#include <QImageReader>
#include <QTimer>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QTextBlock>
#include <QTextDocument>
#include <QTextDocumentFragment>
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
        // too close to SemiBold to read as emphasis). The document keeps Normal / Bold / ExtraBold,
        // which is what the markdown writer reads.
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
    if (!fence) {                                   // $math$ being edited, in the accent
        for (const Math::Span &m : Math::find(b.text(), mathBlocked(b))) {
            QTextCharFormat f;
            f.setForeground(accent);
            setFormat(m.start, m.length, f);
        }
    }
}

// ---------------------------------------------------------------------------- handler

DocumentHandler::DocumentHandler(QObject *parent) : QObject(parent)
{
    connect(&m_math, &MathRenderer::ready, this, [this] { collapseAllMath(); });
}

QTextDocument *DocumentHandler::doc() const
{
    return m_document ? m_document->textDocument() : nullptr;
}

// body text size in px: colors.size (the interface scale applied in QML); headings keep their ratio
static int s_bodyPx = 14;

void DocumentHandler::setDocument(QQuickTextDocument *document)
{
    if (document == m_document)
        return;
    if (doc())
        doc()->disconnect(this);
    m_document = document;
    if (QTextDocument *d = doc()) {
        connect(d, &QTextDocument::modificationChanged, this, &DocumentHandler::modifiedChanged);
        m_decorator = new Decorator(d);
        setColors(m_colors);
        d->setDocumentMargin(0);
    }
    emit documentChanged();
}

void DocumentHandler::setColors(const QVariantMap &c)
{
    m_colors = c;
    if (m_decorator) {
        auto col = [&](const char *k, const char *fallback) {
            const QVariant v = c.value(QString::fromLatin1(k));
            return v.isValid() ? v.value<QColor>() : QColor(QString::fromLatin1(fallback));
        };
        m_decorator->text = col("text", "#abb2bf");
        m_decorator->heading = col("heading", "#d7dae0");
        m_decorator->muted = col("muted", "#9da5b4");
        m_decorator->faint = col("faint", "#7f848e");
        m_decorator->accent = col("accent", "#61afef");
        m_decorator->code = col("code", "#c678dd");
        m_decorator->well = col("well", "#2a2e35");
        m_decorator->rehighlight();
        if (QTextDocument *d = doc())
            d->setModified(d->isModified());   // rehighlight does not touch the text
    }
    const int px = c.value(QStringLiteral("size"), 14).toInt();
    if (px > 0)
        s_bodyPx = px;                               // takes effect on the next load or reflow()
    refreshMath();
    emit colorsChanged();
}

void DocumentHandler::setCursorPosition(int p)
{
    if (p == m_cursorPosition)
        return;
    m_cursorPosition = p;
    emit cursorPositionChanged();
    emit formatChanged();
    queueMathSync();
}

void DocumentHandler::setSelectionStart(int p)
{
    if (p == m_selectionStart)
        return;
    m_selectionStart = p;
    emit selectionChanged();
}

void DocumentHandler::setSelectionEnd(int p)
{
    if (p == m_selectionEnd)
        return;
    m_selectionEnd = p;
    emit selectionChanged();
}

QTextCursor DocumentHandler::textCursor() const
{
    QTextDocument *d = doc();
    if (!d)
        return {};
    QTextCursor c(d);
    if (m_selectionStart != m_selectionEnd) {
        c.setPosition(m_selectionStart);
        c.setPosition(m_selectionEnd, QTextCursor::KeepAnchor);
    } else {
        c.setPosition(qBound(0, m_cursorPosition, d->characterCount() - 1));
    }
    return c;
}

QTextCursor DocumentHandler::wordCursor() const
{
    QTextCursor c = textCursor();
    if (!c.hasSelection())
        c.select(QTextCursor::WordUnderCursor);
    return c;
}

QTextCharFormat DocumentHandler::charFormat() const
{
    QTextCursor c = textCursor();
    if (c.isNull())
        return {};
    if (!c.hasSelection() && c.position() > c.block().position())
        return c.charFormat();
    if (c.hasSelection())
        return c.charFormat();
    QTextCursor n(c);
    n.movePosition(QTextCursor::NextCharacter, QTextCursor::KeepAnchor);
    return n.charFormat();
}

bool DocumentHandler::bold() const { return !heading() && charFormat().fontWeight() >= QFont::DemiBold; }
bool DocumentHandler::italic() const { return charFormat().fontItalic(); }
bool DocumentHandler::underline() const { return charFormat().fontUnderline(); }
bool DocumentHandler::strike() const { return charFormat().fontStrikeOut(); }
bool DocumentHandler::code() const { return charFormat().fontFixedPitch(); }
QString DocumentHandler::link() const
{
    const QTextCharFormat f = charFormat();
    return f.isAnchor() ? f.anchorHref() : QString();
}
int DocumentHandler::heading() const
{
    QTextCursor c = textCursor();
    return c.isNull() ? 0 : c.blockFormat().headingLevel();
}
QString DocumentHandler::list() const
{
    QTextCursor c = textCursor();
    if (c.isNull() || !c.currentList())
        return {};
    if (c.blockFormat().marker() != QTextBlockFormat::MarkerType::NoMarker)
        return QStringLiteral("task");
    const auto st = c.currentList()->format().style();
    return st == QTextListFormat::ListDecimal || st == QTextListFormat::ListLowerAlpha
                   || st == QTextListFormat::ListUpperAlpha
               ? QStringLiteral("number")
               : QStringLiteral("bullet");
}
bool DocumentHandler::quote() const
{
    QTextCursor c = textCursor();
    return !c.isNull() && c.blockFormat().intProperty(QTextFormat::BlockQuoteLevel) > 0;
}
bool DocumentHandler::codeBlock() const
{
    QTextCursor c = textCursor();
    return !c.isNull() && c.blockFormat().hasProperty(QTextFormat::BlockCodeFence);
}
bool DocumentHandler::inTable() const
{
    QTextCursor c = textCursor();
    return !c.isNull() && c.currentTable();
}

// ---------------------------------------------------------------------------- files

QString DocumentHandler::fileName() const
{
    return m_fileUrl.isEmpty() ? QStringLiteral("untitled.md") : QFileInfo(m_fileUrl.toLocalFile()).fileName();
}

QUrl DocumentHandler::folder() const
{
    if (m_fileUrl.isEmpty())
        return QUrl::fromLocalFile(QDir::homePath());
    return QUrl::fromLocalFile(QFileInfo(m_fileUrl.toLocalFile()).absolutePath());
}

bool DocumentHandler::modified() const
{
    return doc() && doc()->isModified();
}

static int headingPx(int level)
{
    static const int sizes[] = {14, 28, 21, 17, 15, 14, 14};
    return qRound(sizes[qBound(0, level, 6)] * s_bodyPx / 14.0);
}

// the look of a block that the text area itself must lay out: heading size and weight, and
// air around paragraphs. Neither is written back (see markdownwriter.cpp).
static void styleBlock(QTextCursor &c, const QTextBlock &b)
{
    const int level = b.blockFormat().headingLevel();
    // per fragment, so bold/italic/code/links inside the block keep their own format; the
    // importer's FontSizeAdjustment has to go, or it overrides the pixel size
    QList<QPair<int, int>> ranges;
    for (auto it = b.begin(); !it.atEnd(); ++it)
        if (it.fragment().isValid())
            ranges.append({it.fragment().position(), it.fragment().length()});
    for (const auto &r : ranges) {
        QTextCursor s(c.document());
        s.setPosition(r.first);
        s.setPosition(r.first + r.second, QTextCursor::KeepAnchor);
        QTextCharFormat f = s.charFormat();
        QTextCursor probe(c.document());
        probe.setPosition(r.first + 1);
        f = probe.charFormat();
        f.clearProperty(QTextFormat::FontSizeAdjustment);
        f.clearProperty(QTextFormat::FontPointSize);
        f.setProperty(QTextFormat::FontPixelSize, headingPx(level));
        if (level)
            f.setFontWeight(QFont::ExtraBold);
        else if (f.fontWeight() == QFont::ExtraBold)
            f.setFontWeight(QFont::Normal);        // a heading's weight, once it stops being one
        s.setCharFormat(f);
    }
    if (ranges.isEmpty()) {                        // an empty block: what you type next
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
    bf.setBottomMargin(listItem ? 4 : level ? 8 : 12);
    bf.setLineHeight(level ? 115 : 150, QTextBlockFormat::ProportionalHeight);
    s.mergeBlockFormat(bf);
}

void DocumentHandler::restyle(int from, int to)
{
    QTextDocument *d = doc();
    if (!d)
        return;
    QTextCursor c(d);
    for (QTextBlock b = d->findBlock(from); b.isValid() && b.position() <= to; b = b.next())
        styleBlock(c, b);
}

void DocumentHandler::afterLoad()
{
    QTextDocument *d = doc();
    restyle(0, d->characterCount());
    const QColor line(m_colors.value(QStringLiteral("line"), QStringLiteral("#3e4451")).toString());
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
    // the math lifted out before the import goes back as its source, then renders
    if (!m_protected.isEmpty()) {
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
                c.insertText(m_protected.value(hits[i].captured(1).toInt()));
            }
        }
        m_protected.clear();
    }
    m_open = QTextCursor(d->findBlock(qMax(0, m_cursorPosition)));
    collapseAllMath();
    fitImages();
    d->clearUndoRedoStacks();
    d->setModified(false);
    refresh();
    emit fileChanged();
    emit formatChanged();
    emit loaded();
}

bool DocumentHandler::load(const QUrl &url)
{
    QTextDocument *d = doc();
    const QString path = url.isLocalFile() ? url.toLocalFile() : url.toString();
    QFile f(path);
    if (!d || !f.open(QIODevice::ReadOnly)) {
        emit error(tr("couldn't open %1").arg(path));
        return false;
    }
    m_fileUrl = QUrl::fromLocalFile(QFileInfo(path).absoluteFilePath());
    d->setBaseUrl(folder().toString() + QLatin1Char('/'));
    const QString text = QString::fromUtf8(f.readAll());
    if (path.endsWith(QStringLiteral(".txt"), Qt::CaseInsensitive))
        d->setPlainText(text);
    else
        importMarkdown(text);
    afterLoad();
    return true;
}

QString DocumentHandler::markdown() const
{
    return toMarkdown(doc());
}

void DocumentHandler::setMarkdown(const QString &md)
{
    if (QTextDocument *d = doc()) {
        importMarkdown(md);
        afterLoad();
        d->setModified(true);
    }
}

// the same markdown, laid out again at the current sizes (after an interface scale change: the
// text area's new font would otherwise flatten the weights). Keeps the modified state.
void DocumentHandler::reflow()
{
    QTextDocument *d = doc();
    if (!d || d->isEmpty())
        return;
    const bool wasModified = d->isModified();
    importMarkdown(markdown());
    afterLoad();
    d->setModified(wasModified);
}

// ---------------------------------------------------------------------------- math

// Qt's markdown reader would take _ and * inside $…$ for emphasis: lift every formula out (code,
// fenced or `inline`, keeps its dollars), import, and let afterLoad() put the sources back.
void DocumentHandler::importMarkdown(const QString &md)
{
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
    m_protected.clear();
    QString out = md;
    for (const Math::Span &m : spans)
        m_protected.append(Math::source(QString(m.tex).replace(QLatin1Char('\n'), QLatin1Char(' ')), m.display));
    for (int i = spans.size() - 1; i >= 0; --i)
        out.replace(spans[i].start, spans[i].length, QChar(0xE000) + QString::number(i) + QChar(0xE001));
    doc()->setMarkdown(out, kDialect);
}

MathRenderer::Style DocumentHandler::mathStyle(const QTextBlock &b) const
{
    MathRenderer::Style st;
    st.color = m_decorator ? m_decorator->text : QColor(QStringLiteral("#abb2bf"));
    st.px = headingPx(b.blockFormat().headingLevel());
    QFont f(kMono);
    f.setPixelSize(st.px);
    st.descent = QFontMetrics(f).descent();
    return st;
}

void DocumentHandler::queueMathSync()
{
    if (m_mathQueued)
        return;
    m_mathQueued = true;
    // not from inside the text area's own cursor update: edit the document a moment later
    QTimer::singleShot(0, this, [this] { m_mathQueued = false; syncMath(); });
}

void DocumentHandler::syncMath()
{
    QTextDocument *d = doc();
    if (!d)
        return;
    const QTextBlock cur = d->findBlock(qBound(0, m_cursorPosition, d->characterCount() - 1));
    if (!m_open.isNull() && m_open.block() == cur)
        return;
    const bool wasModified = d->isModified();
    QTextCursor edit(d);
    edit.beginEditBlock();
    if (!m_open.isNull())
        collapseMath(m_open.block());
    expandMath(cur);
    edit.endEditBlock();
    m_open = QTextCursor(cur);
    d->setModified(wasModified);
}

bool DocumentHandler::collapseMath(const QTextBlock &b)
{
    QTextDocument *d = doc();
    if (!d || !b.isValid() || b.blockFormat().hasProperty(QTextFormat::BlockCodeFence) || b.blockFormat().nonBreakableLines())
        return false;
    const QString text = b.text();
    if (!text.contains(QLatin1Char('$')))
        return false;
    const QList<Math::Span> spans = Math::find(text, mathBlocked(b));
    const MathRenderer::Style st = mathStyle(b);
    bool changed = false;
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
        changed = true;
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
    return changed;
}

bool DocumentHandler::expandMath(const QTextBlock &b)
{
    QTextDocument *d = doc();
    if (!d || !b.isValid())
        return false;
    QList<QPair<int, QTextCharFormat>> found;
    for (auto it = b.begin(); !it.atEnd(); ++it) {
        const QTextFragment f = it.fragment();
        if (f.isValid() && (f.charFormat().hasProperty(Math::Tex) || f.charFormat().hasProperty(Math::Pad)))
            for (int k = 0; k < f.length(); ++k)                 // adjacent formulas share a fragment
                found.append({f.position() + k, f.charFormat()});
    }
    if (found.isEmpty())
        return false;
    const int level = b.blockFormat().headingLevel();
    QTextCharFormat plain;
    plain.setProperty(QTextFormat::FontPixelSize, headingPx(level));
    plain.setFontWeight(level ? QFont::ExtraBold : QFont::Normal);
    for (int i = found.size() - 1; i >= 0; --i) {
        QTextCursor c(d);
        c.setPosition(found[i].first);
        c.setPosition(found[i].first + 1, QTextCursor::KeepAnchor);
        const QTextCharFormat cf = c.charFormat();               // the object's own format
        if (cf.hasProperty(Math::Pad)) {
            c.removeSelectedText();
            continue;
        }
        if (!cf.hasProperty(Math::Tex))
            continue;
        c.insertText(Math::source(cf.stringProperty(Math::Tex), cf.boolProperty(Math::Display)), plain);
    }
    if (b.blockFormat().hasProperty(Math::Display)) {
        QTextCursor c(b);
        QTextBlockFormat bf = b.blockFormat();
        bf.clearProperty(Math::Display);
        bf.setAlignment(Qt::AlignLeft);
        c.setBlockFormat(bf);
    }
    return true;
}

void DocumentHandler::collapseAllMath()
{
    QTextDocument *d = doc();
    if (!d)
        return;
    const QTextBlock open = m_open.isNull() ? QTextBlock() : m_open.block();
    const bool wasModified = d->isModified();
    QTextCursor edit(d);
    edit.beginEditBlock();
    for (QTextBlock b = d->begin(); b.isValid(); b = b.next())
        if (b != open)
            collapseMath(b);
    edit.endEditBlock();
    d->setModified(wasModified);
}

void DocumentHandler::refreshMath()
{
    QTextDocument *d = doc();
    if (!d || !m_decorator)
        return;
    const QString id = m_decorator->text.name() + QString::number(s_bodyPx);
    if (id == m_mathStyleId)
        return;
    m_mathStyleId = id;
    const bool wasModified = d->isModified();
    QTextCursor edit(d);
    edit.beginEditBlock();
    for (QTextBlock b = d->begin(); b.isValid(); b = b.next())
        expandMath(b);
    edit.endEditBlock();
    d->setModified(wasModified);
    collapseAllMath();
}

bool DocumentHandler::saveAs(const QUrl &url)
{
    m_fileUrl = url;
    emit fileChanged();
    return save();
}

bool DocumentHandler::save()
{
    QTextDocument *d = doc();
    if (!d || m_fileUrl.isEmpty())
        return false;
    const QString path = m_fileUrl.toLocalFile();
    const QString tmp = path + QStringLiteral(".shade-tmp");
    QFile f(tmp);
    if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        emit error(tr("couldn't write %1").arg(path));
        return false;
    }
    const QString text = path.endsWith(QStringLiteral(".txt"), Qt::CaseInsensitive) ? d->toPlainText() : markdown();
    f.write(text.toUtf8());
    f.close();
    // replace atomically, so a crash mid-write never leaves half a note
    QFile::remove(path + QStringLiteral(".shade-old"));
    if (QFile::exists(path) && !QFile::rename(path, path + QStringLiteral(".shade-old"))) {
        QFile::remove(tmp);
        emit error(tr("couldn't replace %1").arg(path));
        return false;
    }
    if (!QFile::rename(tmp, path)) {
        QFile::rename(path + QStringLiteral(".shade-old"), path);
        emit error(tr("couldn't write %1").arg(path));
        return false;
    }
    QFile::remove(path + QStringLiteral(".shade-old"));
    d->setModified(false);
    d->setBaseUrl(folder().toString() + QLatin1Char('/'));
    emit fileChanged();
    return true;
}

void DocumentHandler::newFile()
{
    if (QTextDocument *d = doc()) {
        d->clear();
        m_fileUrl.clear();
        afterLoad();
    }
}

// ---------------------------------------------------------------------------- inline

void DocumentHandler::mergeFormat(const QTextCharFormat &f)
{
    QTextCursor c = wordCursor();
    if (c.isNull())
        return;
    c.mergeCharFormat(f);
    emit formatChanged();
}

void DocumentHandler::toggleBold()
{
    QTextCharFormat f;
    f.setFontWeight(bold() ? QFont::Normal : QFont::Bold);
    mergeFormat(f);
}

void DocumentHandler::toggleItalic()
{
    QTextCharFormat f;
    f.setFontItalic(!italic());
    mergeFormat(f);
}

void DocumentHandler::toggleUnderline()
{
    QTextCharFormat f;
    f.setFontUnderline(!underline());
    mergeFormat(f);
}

void DocumentHandler::toggleStrike()
{
    QTextCharFormat f;
    f.setFontStrikeOut(!strike());
    mergeFormat(f);
}

void DocumentHandler::toggleCode()
{
    QTextCharFormat f;
    f.setFontFixedPitch(!code());
    mergeFormat(f);
}

void DocumentHandler::setLink(const QString &href)
{
    QTextCursor c = wordCursor();
    if (c.isNull())
        return;
    QTextCharFormat f;
    f.setAnchor(!href.isEmpty());
    f.setAnchorHref(href);
    if (!c.hasSelection() && !href.isEmpty()) {          // nothing selected: insert the address
        c.insertText(href, f);
    } else {
        c.mergeCharFormat(f);
    }
    emit formatChanged();
}

QString DocumentHandler::linkAt(int position) const
{
    QTextDocument *d = doc();
    if (!d)
        return {};
    QTextCursor c(d);
    c.setPosition(qBound(0, position + 1, d->characterCount() - 1));
    const QTextCharFormat f = c.charFormat();
    return f.isAnchor() ? f.anchorHref() : QString();
}

// ---------------------------------------------------------------------------- blocks

void DocumentHandler::plainBlock(QTextCursor &c)
{
    if (QTextList *l = c.currentList())
        l->remove(c.block());
    QTextBlockFormat bf = c.blockFormat();
    bf.setHeadingLevel(0);
    bf.setMarker(QTextBlockFormat::MarkerType::NoMarker);
    bf.setIndent(0);
    bf.setProperty(QTextFormat::BlockQuoteLevel, 0);
    bf.setLeftMargin(0);
    c.setBlockFormat(bf);
}

void DocumentHandler::setHeading(int level)
{
    QTextCursor c = textCursor();
    if (c.isNull())
        return;
    c.beginEditBlock();
    if (c.currentList())
        c.currentList()->remove(c.block());
    QTextBlockFormat bf = c.blockFormat();
    bf.setHeadingLevel(qBound(0, level, 6));
    bf.setMarker(QTextBlockFormat::MarkerType::NoMarker);
    c.setBlockFormat(bf);
    restyle(c.selectionStart(), c.selectionEnd());
    c.endEditBlock();
    emit formatChanged();
    refresh();
}

void DocumentHandler::setList(const QString &style)
{
    QTextCursor c = textCursor();
    if (c.isNull())
        return;
    c.beginEditBlock();
    QTextBlockFormat bf = c.blockFormat();
    bf.setHeadingLevel(0);
    if (style.isEmpty()) {
        if (QTextList *l = c.currentList()) {
            for (QTextBlock b = c.document()->findBlock(c.selectionStart());
                 b.isValid() && b.position() <= c.selectionEnd(); b = b.next())
                l->remove(b);
        }
        bf.setIndent(0);
        bf.setMarker(QTextBlockFormat::MarkerType::NoMarker);
        c.setBlockFormat(bf);
    } else {
        QTextListFormat lf;
        lf.setStyle(style == QStringLiteral("number") ? QTextListFormat::ListDecimal : QTextListFormat::ListDisc);
        lf.setIndent(1);
        if (c.currentList()) {
            QTextListFormat cur = c.currentList()->format();
            cur.setStyle(lf.style());
            c.currentList()->setFormat(cur);
        } else {
            c.createList(lf);
        }
        bf = c.blockFormat();
        bf.setMarker(style == QStringLiteral("task") ? QTextBlockFormat::MarkerType::Unchecked
                                                       : QTextBlockFormat::MarkerType::NoMarker);
        c.setBlockFormat(bf);
    }
    c.endEditBlock();
    emit formatChanged();
}

void DocumentHandler::toggleQuote()
{
    QTextCursor c = textCursor();
    if (c.isNull())
        return;
    const bool on = !quote();
    QTextBlockFormat bf;
    bf.setProperty(QTextFormat::BlockQuoteLevel, on ? 1 : 0);
    bf.setLeftMargin(on ? 24 : 0);
    c.mergeBlockFormat(bf);
    emit formatChanged();
}

void DocumentHandler::markCodeBlock(QTextCursor &c, bool on)
{
    QTextBlockFormat bf = c.blockFormat();
    if (on) {
        if (c.currentList())
            c.currentList()->remove(c.block());
        bf.setHeadingLevel(0);
        bf.setProperty(QTextFormat::BlockCodeFence, QStringLiteral("`"));
        bf.setNonBreakableLines(true);
    } else {
        bf.clearProperty(QTextFormat::BlockCodeFence);
        bf.clearProperty(QTextFormat::BlockCodeLanguage);
        bf.setNonBreakableLines(false);
    }
    c.setBlockFormat(bf);
}

void DocumentHandler::toggleCodeBlock()
{
    QTextCursor c = textCursor();
    if (c.isNull())
        return;
    c.beginEditBlock();
    markCodeBlock(c, !codeBlock());
    c.endEditBlock();
    emit formatChanged();
}

void DocumentHandler::insertTable(int rows, int columns)
{
    QTextCursor c = textCursor();
    if (c.isNull())
        return;
    QTextTableFormat tf;
    tf.setBorder(1);
    tf.setBorderStyle(QTextFrameFormat::BorderStyle_Solid);
    tf.setBorderBrush(QColor(m_colors.value(QStringLiteral("line"), QStringLiteral("#3e4451")).toString()));
    tf.setBorderCollapse(true);
    tf.setCellPadding(6);
    tf.setCellSpacing(0);
    tf.setHeaderRowCount(1);
    tf.setWidth(QTextLength(QTextLength::PercentageLength, 100));
    c.beginEditBlock();
    if (!c.block().text().isEmpty())
        c.insertBlock();
    c.insertTable(qMax(2, rows), qMax(1, columns), tf);
    c.endEditBlock();
}

void DocumentHandler::insertImage(const QUrl &url)
{
    QTextCursor c = textCursor();
    if (c.isNull())
        return;
    QString name = url.isLocalFile() ? url.toLocalFile() : url.toString();
    const QString base = folder().toLocalFile();
    if (url.isLocalFile() && name.startsWith(base + QLatin1Char('/')))
        name = name.mid(base.size() + 1);         // keep notes portable: relative to the file
    QTextImageFormat f;
    f.setName(name);
    c.insertImage(f);
    fitImages();
}

// the table holding position, in document coordinates (empty when there is none)
QRectF DocumentHandler::tableRect(int position) const
{
    QTextDocument *d = doc();
    if (!d || position < 0 || position >= d->characterCount())
        return {};
    QTextCursor c(d);
    c.setPosition(position);
    QTextTable *t = c.currentTable();
    return t ? d->documentLayout()->frameBoundingRect(t) : QRectF();
}

// a row under / a column right of the table holding position; returns where its first cell starts
int DocumentHandler::addTableRow(int position)
{
    QTextDocument *d = doc();
    if (!d || position < 0 || position >= d->characterCount())
        return -1;
    QTextCursor c(d);
    c.setPosition(position);
    QTextTable *t = c.currentTable();
    if (!t)
        return -1;
    c.beginEditBlock();
    t->appendRows(1);
    restyle(t->firstPosition(), t->lastPosition());
    c.endEditBlock();
    return t->cellAt(t->rows() - 1, 0).firstCursorPosition().position();
}

int DocumentHandler::addTableColumn(int position)
{
    QTextDocument *d = doc();
    if (!d || position < 0 || position >= d->characterCount())
        return -1;
    QTextCursor c(d);
    c.setPosition(position);
    QTextTable *t = c.currentTable();
    if (!t)
        return -1;
    const int row = qMax(0, t->cellAt(c).row());
    c.beginEditBlock();
    t->appendColumns(1);
    restyle(t->firstPosition(), t->lastPosition());
    c.endEditBlock();
    return t->cellAt(row, t->columns() - 1).firstCursorPosition().position();
}

// Pictures fill the text column: wider ones shrink, smaller ones grow (pictures in tables keep
// their size). The size goes on the image format, which the markdown writer ignores; like the
// math, it doesn't count as an edit of the note.
void DocumentHandler::fitImages()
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
    const bool wasModified = d->isModified();
    const bool hadUndo = d->isUndoAvailable() || d->isRedoAvailable();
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
    if (!hadUndo)
        d->clearUndoRedoStacks();      // a note just opened: Ctrl+Z has nothing to undo yet
    d->setModified(wasModified);
}

void DocumentHandler::insertRule()
{
    QTextCursor c = textCursor();
    if (c.isNull())
        return;
    c.beginEditBlock();
    c.movePosition(QTextCursor::EndOfBlock);
    QTextBlockFormat rule;
    rule.setProperty(QTextFormat::BlockTrailingHorizontalRulerWidth,
                     QTextLength(QTextLength::PercentageLength, 100));
    c.insertBlock(rule, QTextCharFormat());
    c.insertBlock(QTextBlockFormat(), QTextCharFormat());
    c.endEditBlock();
}

bool DocumentHandler::isTask(int position) const
{
    QTextDocument *d = doc();
    if (!d)
        return false;
    return d->findBlock(position).blockFormat().marker() != QTextBlockFormat::MarkerType::NoMarker;
}

void DocumentHandler::toggleTask(int position)
{
    QTextDocument *d = doc();
    if (!d)
        return;
    QTextBlock b = d->findBlock(position);
    QTextBlockFormat bf = b.blockFormat();
    if (bf.marker() == QTextBlockFormat::MarkerType::NoMarker)
        return;
    bf.setMarker(bf.marker() == QTextBlockFormat::MarkerType::Checked ? QTextBlockFormat::MarkerType::Unchecked
                                                                      : QTextBlockFormat::MarkerType::Checked);
    QTextCursor c(b);
    c.setBlockFormat(bf);
    if (m_decorator)
        m_decorator->rehighlightBlock(b);
}

bool DocumentHandler::blockIsEmpty(int position) const
{
    QTextDocument *d = doc();
    return d && d->findBlock(position).text().isEmpty();
}

// ---------------------------------------------------------------------------- typing

bool DocumentHandler::space()
{
    QTextDocument *d = doc();
    if (!d || m_selectionStart != m_selectionEnd)
        return false;
    QTextCursor c(d);
    c.setPosition(m_cursorPosition);
    if (c.currentTable() || codeBlock())
        return false;
    const QTextBlock b = c.block();
    const QString prefix = b.text().left(m_cursorPosition - b.position());

    static const QRegularExpression heading(QStringLiteral("^(#{1,6})$"));
    static const QRegularExpression bullet(QStringLiteral("^[-*+]$"));
    static const QRegularExpression number(QStringLiteral("^\\d{1,3}[.)]$"));
    static const QRegularExpression task(QStringLiteral("^(?:[-*+] )?\\[( |x|X)?\\]$"));

    QString kind;
    int level = 0;
    bool checked = false;
    QRegularExpressionMatch m;
    if ((m = heading.match(prefix)).hasMatch()) { kind = QStringLiteral("heading"); level = m.captured(1).size(); }
    else if (bullet.match(prefix).hasMatch()) kind = QStringLiteral("bullet");
    else if (number.match(prefix).hasMatch()) kind = QStringLiteral("number");
    else if ((m = task.match(prefix)).hasMatch()) { kind = QStringLiteral("task"); checked = m.captured(1).trimmed().size() > 0; }
    else if (prefix == QStringLiteral(">")) kind = QStringLiteral("quote");
    else return false;

    c.beginEditBlock();
    c.setPosition(b.position());
    c.setPosition(m_cursorPosition, QTextCursor::KeepAnchor);
    c.removeSelectedText();
    if (kind == QStringLiteral("heading")) {
        QTextBlockFormat bf = c.blockFormat();
        bf.setHeadingLevel(level);
        c.setBlockFormat(bf);
        restyle(c.position(), c.position());
    } else if (kind == QStringLiteral("quote")) {
        QTextBlockFormat bf;
        bf.setProperty(QTextFormat::BlockQuoteLevel, 1);
        bf.setLeftMargin(24);
        c.mergeBlockFormat(bf);
    } else {
        QTextListFormat lf;
        lf.setStyle(kind == QStringLiteral("number") ? QTextListFormat::ListDecimal : QTextListFormat::ListDisc);
        lf.setIndent(1);
        if (!c.currentList())
            c.createList(lf);
        if (kind == QStringLiteral("task")) {
            QTextBlockFormat bf = c.blockFormat();
            bf.setMarker(checked ? QTextBlockFormat::MarkerType::Checked : QTextBlockFormat::MarkerType::Unchecked);
            c.setBlockFormat(bf);
        }
    }
    c.endEditBlock();
    emit formatChanged();
    refresh();
    return true;
}

bool DocumentHandler::enter()
{
    QTextDocument *d = doc();
    if (!d || m_selectionStart != m_selectionEnd)
        return false;
    QTextCursor c(d);
    c.setPosition(m_cursorPosition);
    const QTextBlock b = c.block();
    const QTextBlockFormat bf = b.blockFormat();
    const bool atEnd = m_cursorPosition == b.position() + b.length() - 1;

    // "```lang" + Enter opens a code block
    static const QRegularExpression fence(QStringLiteral("^```\\s*([\\w+#.-]*)$"));
    const auto m = fence.match(b.text());
    if (m.hasMatch() && atEnd && !bf.hasProperty(QTextFormat::BlockCodeFence)) {
        c.beginEditBlock();
        c.setPosition(b.position());
        c.setPosition(b.position() + b.length() - 1, QTextCursor::KeepAnchor);
        c.removeSelectedText();
        markCodeBlock(c, true);
        if (!m.captured(1).isEmpty()) {
            QTextBlockFormat f = c.blockFormat();
            f.setProperty(QTextFormat::BlockCodeLanguage, m.captured(1));
            c.setBlockFormat(f);
        }
        c.endEditBlock();
        emit formatChanged();
        return true;
    }
    // an empty list item, quote line or last code line ends the list / quote / code block
    if (b.text().isEmpty()) {
        if (c.currentList() || bf.intProperty(QTextFormat::BlockQuoteLevel) > 0
            || bf.hasProperty(QTextFormat::BlockCodeFence)) {
            c.beginEditBlock();
            plainBlock(c);
            markCodeBlock(c, false);
            c.endEditBlock();
            emit formatChanged();
            return true;
        }
    }
    // after a heading comes body text
    if (bf.headingLevel() && atEnd) {
        QTextBlockFormat next = bf;
        next.setHeadingLevel(0);
        QTextCharFormat body;
        body.setProperty(QTextFormat::FontPixelSize, headingPx(0));
        body.setFontWeight(QFont::Normal);
        c.beginEditBlock();
        c.insertBlock(next, body);
        restyle(c.position(), c.position());
        c.endEditBlock();
        emit formatChanged();
        return true;
    }
    // a new task starts unchecked
    if (bf.marker() == QTextBlockFormat::MarkerType::Checked && atEnd) {
        QTextBlockFormat next = bf;
        next.setMarker(QTextBlockFormat::MarkerType::Unchecked);
        c.insertBlock(next);
        return true;
    }
    return false;
}

bool DocumentHandler::backspace()
{
    QTextDocument *d = doc();
    if (!d || m_selectionStart != m_selectionEnd)
        return false;
    QTextCursor c(d);
    c.setPosition(m_cursorPosition);
    const QTextBlock b = c.block();
    if (m_cursorPosition != b.position())
        return false;
    const QTextBlockFormat bf = b.blockFormat();
    if (c.currentList() || bf.headingLevel() || bf.intProperty(QTextFormat::BlockQuoteLevel) > 0
        || bf.hasProperty(QTextFormat::BlockCodeFence)) {
        c.beginEditBlock();
        plainBlock(c);
        markCodeBlock(c, false);
        restyle(c.position(), c.position());
        c.endEditBlock();
        emit formatChanged();
        refresh();
        return true;
    }
    return false;
}

int DocumentHandler::line() const
{
    QTextDocument *d = doc();
    return d ? d->findBlock(qMax(0, m_cursorPosition)).blockNumber() + 1 : 0;
}

int DocumentHandler::column() const
{
    QTextDocument *d = doc();
    return d ? qMax(0, m_cursorPosition) - d->findBlock(qMax(0, m_cursorPosition)).position() + 1 : 0;
}

void DocumentHandler::refresh()
{
    QTextDocument *d = doc();
    if (!d)
        return;
    static const QRegularExpression ws(QStringLiteral("\\s+"));
    const QString all = d->toPlainText();
    m_words = all.split(ws, Qt::SkipEmptyParts).size();
    emit statsChanged();

    QVariantList out;
    for (QTextBlock b = d->begin(); b.isValid(); b = b.next()) {
        if (const int h = b.blockFormat().headingLevel())
            out.append(QVariantMap{{QStringLiteral("text"), b.text()},
                                   {QStringLiteral("level"), h},
                                   {QStringLiteral("position"), b.position()}});
    }
    if (out != m_outline) {
        m_outline = out;
        emit outlineChanged();
    }
}

#pragma once

#include "mathrender.h"

#include <QColor>
#include <QHash>
#include <QSize>
#include <QObject>
#include <QRectF>
#include <QPointer>
#include <QQuickTextDocument>
#include <QSyntaxHighlighter>
#include <QTextCursor>
#include <QUrl>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// Paints the rendered markdown (heading sizes, code, quotes, links) as layout formats only, so
// the look never enters the document: nothing to undo, nothing written to the .md file.
class Decorator : public QSyntaxHighlighter
{
public:
    using QSyntaxHighlighter::QSyntaxHighlighter;
    QColor text, heading, muted, faint, accent, code, well;

protected:
    void highlightBlock(const QString &text) override;
};

// The WYSIWYG side of the editor: the QTextDocument behind the TextArea, read from and written
// to markdown (GitHub dialect), with the formatting commands the toolbar and shortcuts call.
class DocumentHandler : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(int cursorPosition READ cursorPosition WRITE setCursorPosition NOTIFY cursorPositionChanged)
    Q_PROPERTY(int selectionStart READ selectionStart WRITE setSelectionStart NOTIFY selectionChanged)
    Q_PROPERTY(int selectionEnd READ selectionEnd WRITE setSelectionEnd NOTIFY selectionChanged)

    Q_PROPERTY(bool bold READ bold NOTIFY formatChanged)
    Q_PROPERTY(bool italic READ italic NOTIFY formatChanged)
    Q_PROPERTY(bool underline READ underline NOTIFY formatChanged)
    Q_PROPERTY(bool strike READ strike NOTIFY formatChanged)
    Q_PROPERTY(bool code READ code NOTIFY formatChanged)
    Q_PROPERTY(QString link READ link NOTIFY formatChanged)
    Q_PROPERTY(int heading READ heading NOTIFY formatChanged)
    Q_PROPERTY(QString list READ list NOTIFY formatChanged)
    Q_PROPERTY(bool quote READ quote NOTIFY formatChanged)
    Q_PROPERTY(bool codeBlock READ codeBlock NOTIFY formatChanged)
    Q_PROPERTY(bool inTable READ inTable NOTIFY formatChanged)

    Q_PROPERTY(QUrl fileUrl READ fileUrl NOTIFY fileChanged)
    Q_PROPERTY(QString fileName READ fileName NOTIFY fileChanged)
    Q_PROPERTY(QUrl folder READ folder NOTIFY fileChanged)
    Q_PROPERTY(bool modified READ modified NOTIFY modifiedChanged)
    Q_PROPERTY(int words READ words NOTIFY statsChanged)
    Q_PROPERTY(int line READ line NOTIFY cursorPositionChanged)
    Q_PROPERTY(int column READ column NOTIFY cursorPositionChanged)
    Q_PROPERTY(QVariantList outline READ outline NOTIFY outlineChanged)
    Q_PROPERTY(QVariantMap colors READ colors WRITE setColors NOTIFY colorsChanged)

public:
    explicit DocumentHandler(QObject *parent = nullptr);

    QQuickTextDocument *document() const { return m_document; }
    void setDocument(QQuickTextDocument *document);
    int cursorPosition() const { return m_cursorPosition; }
    void setCursorPosition(int p);
    int selectionStart() const { return m_selectionStart; }
    void setSelectionStart(int p);
    int selectionEnd() const { return m_selectionEnd; }
    void setSelectionEnd(int p);

    bool bold() const;
    bool italic() const;
    bool underline() const;
    bool strike() const;
    bool code() const;
    QString link() const;
    int heading() const;
    QString list() const;
    bool quote() const;
    bool codeBlock() const;
    bool inTable() const;

    QUrl fileUrl() const { return m_fileUrl; }
    QString fileName() const;
    QUrl folder() const;
    bool modified() const;
    int words() const { return m_words; }
    int line() const;
    int column() const;
    QVariantList outline() const { return m_outline; }
    QVariantMap colors() const { return m_colors; }
    void setColors(const QVariantMap &c);
    Q_INVOKABLE void reflow();

    // files
    Q_INVOKABLE bool load(const QUrl &url);
    Q_INVOKABLE bool save();
    Q_INVOKABLE bool saveAs(const QUrl &url);
    Q_INVOKABLE void newFile();
    Q_INVOKABLE QString markdown() const;
    Q_INVOKABLE void setMarkdown(const QString &md);

    // inline
    Q_INVOKABLE void toggleBold();
    Q_INVOKABLE void toggleItalic();
    Q_INVOKABLE void toggleUnderline();
    Q_INVOKABLE void toggleStrike();
    Q_INVOKABLE void toggleCode();
    Q_INVOKABLE void setLink(const QString &href);
    Q_INVOKABLE QString linkAt(int position) const;

    // blocks
    Q_INVOKABLE void setHeading(int level);
    Q_INVOKABLE void setList(const QString &style);          // "", "bullet", "number", "task"
    Q_INVOKABLE void toggleQuote();
    Q_INVOKABLE void toggleCodeBlock();
    Q_INVOKABLE void insertTable(int rows, int columns);
    Q_INVOKABLE void insertImage(const QUrl &url);
    Q_INVOKABLE void insertRule();
    Q_INVOKABLE void fitImages();                            // after the column's width changes
    Q_INVOKABLE QRectF tableRect(int position) const;
    Q_INVOKABLE int addTableRow(int position);
    Q_INVOKABLE int addTableColumn(int position);
    Q_INVOKABLE bool isTask(int position) const;
    Q_INVOKABLE void toggleTask(int position);
    Q_INVOKABLE bool blockIsEmpty(int position) const;

    // typing: markdown shortcuts ("# ", "- ", "1. ", "> ", "[ ] ", "```") and Enter in lists,
    // headings and code; each returns true when it handled the key
    Q_INVOKABLE bool space();
    Q_INVOKABLE bool enter();
    Q_INVOKABLE bool backspace();

    Q_INVOKABLE void refresh();               // stats + outline (call after edits, debounced)

signals:
    void documentChanged();
    void cursorPositionChanged();
    void selectionChanged();
    void formatChanged();
    void fileChanged();
    void modifiedChanged();
    void statsChanged();
    void outlineChanged();
    void colorsChanged();
    void loaded();
    void error(const QString &message);

private:
    QTextDocument *doc() const;
    QTextCursor textCursor() const;          // the selection, or the cursor
    QTextCursor wordCursor() const;          // the selection, or the word under the cursor
    QTextCharFormat charFormat() const;
    void mergeFormat(const QTextCharFormat &f);
    void plainBlock(QTextCursor &c);
    void markCodeBlock(QTextCursor &c, bool on);
    void afterLoad();
    void restyle(int from, int to);
    void importMarkdown(const QString &md);

    // math: rendered everywhere but in the block holding the cursor, where it is $source$
    MathRenderer::Style mathStyle(const QTextBlock &b) const;
    void queueMathSync();
    void syncMath();
    bool collapseMath(const QTextBlock &b);     // $…$ → images (those already rendered)
    bool expandMath(const QTextBlock &b);       // images → $…$
    void collapseAllMath();
    void refreshMath();                         // colours or size changed: render again

    QPointer<QQuickTextDocument> m_document;
    QPointer<Decorator> m_decorator;
    int m_cursorPosition = -1;
    int m_selectionStart = 0;
    int m_selectionEnd = 0;
    QUrl m_fileUrl;
    int m_words = 0;
    QVariantList m_outline;
    QVariantMap m_colors;

    QHash<QString, QSize> m_pictures;           // picture sizes as read from disk, by path

    MathRenderer m_math;
    QStringList m_protected;                    // math sources lifted out before the import
    QTextCursor m_open;                         // in the block shown as source
    bool m_mathQueued = false;
    QString m_mathStyleId;
};

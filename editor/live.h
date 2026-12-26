#pragma once

#include <QObject>
#include <QPointer>
#include <QQuickTextDocument>
#include <QSyntaxHighlighter>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// One line of Markdown, read: what its first characters make of it, and the marks inside it.
namespace Md {
enum Kind { Bold, Italic, Strike, Code, Link, Image, Address, Escape };
struct Span {
    Kind kind;
    int from, open, close, to;               // the opening mark is [from, open), the text [open, close), the end mark [close, to)
};
struct Line {
    int indent = 0;                          // white space before the first mark
    int quote = 0;                           // where the quote marks end (0: no quote)
    int heading = 0;                         // 1 … 6
    enum List { None, Bullet, Number, Task } list = None;
    bool done = false;
    int number = 0;                          // of a numbered item
    int box = -1;                            // where a task's [ ] is
    int mark = 0;                            // where the list or heading mark is
    int text = 0;                            // where the text is
    bool rule = false;                       // --- across the page
};
Line line(const QString &t);
QList<Span> spans(const QString &t, int from);
}

// Markdown shown as it is written: the text stays exactly what is in the file, the marks in it are
// drawn as what they mean, and hidden but on the line the cursor is on. Nothing here changes the text
// except the commands, each of them one step to undo.
class Live : public QSyntaxHighlighter
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickTextDocument *source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool on READ on WRITE setOn NOTIFY onChanged)
    Q_PROPERTY(QVariantMap colors READ colors WRITE setColors NOTIFY colorsChanged)
    Q_PROPERTY(int cursor MEMBER m_cursor WRITE setCursor NOTIFY placeChanged)
    Q_PROPERTY(int selectionStart MEMBER m_from WRITE setFrom NOTIFY placeChanged)
    Q_PROPERTY(int selectionEnd MEMBER m_to WRITE setTo NOTIFY placeChanged)
    // what the cursor or the selection is in: bold, italic, strike, code, link (bool), heading (0 … 6),
    // list ("", "bullet", "number", "task"), quote, fence (bool)
    Q_PROPERTY(QVariantMap at READ at NOTIFY atChanged)

public:
    explicit Live(QObject *parent = nullptr);

    QQuickTextDocument *source() const { return m_source; }
    void setSource(QQuickTextDocument *d);
    bool on() const { return m_on; }
    void setOn(bool on);
    QVariantMap colors() const { return m_colors; }
    void setColors(const QVariantMap &c);
    void setCursor(int p);
    void setFrom(int p);
    void setTo(int p);
    QVariantMap at() const { return m_at; }

    // each gives what is to be selected after it, [from, to], or nothing if it did nothing
    Q_INVOKABLE QList<int> mark(const QString &kind, int from, int to);    // bold, italic, strike, code
    Q_INVOKABLE QList<int> link(int from, int to);
    Q_INVOKABLE QList<int> heading(int level, int from, int to);           // the same again: a paragraph
    Q_INVOKABLE QList<int> list(const QString &kind, int from, int to);    // bullet, number, task
    Q_INVOKABLE QList<int> quote(int from, int to);
    Q_INVOKABLE QList<int> fence(int from, int to);
    Q_INVOKABLE QList<int> newLine(int at);                                // Enter in a list or a quote goes on with it
    Q_INVOKABLE QList<int> indent(int from, int to, bool out);             // Tab in a list
    Q_INVOKABLE QList<int> tick(int at);                                   // a click on a task's box
    Q_INVOKABLE QString linkAt(int at) const;

signals:
    void sourceChanged();
    void onChanged();
    void colorsChanged();
    void placeChanged();
    void atChanged();

protected:
    void highlightBlock(const QString &text) override;

private:
    QTextDocument *doc() const { return m_source ? m_source->textDocument() : nullptr; }
    bool fenced(const QTextBlock &b) const;
    void look();
    void put(const QTextBlock &b, const QString &now);
    template<class F> QList<int> eachLine(int from, int to, F change);

    QPointer<QQuickTextDocument> m_source;
    bool m_on = false;
    QVariantMap m_colors, m_at;
    QColor m_text, m_muted, m_faint, m_accent, m_code, m_well;
    int m_cursor = 0, m_from = 0, m_to = 0;
    int m_open = 0;                          // the line that shows its marks
    QTimer m_soon;
};

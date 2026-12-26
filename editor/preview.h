#pragma once

#include "mathrender.h"

#include <QColor>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QQuickTextDocument>
#include <QSize>
#include <QSyntaxHighlighter>
#include <QTextBlock>
#include <QUrl>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Colors and weights of the rendered markdown (code, quotes, links), as layout formats.
class Decorator : public QSyntaxHighlighter
{
public:
    using QSyntaxHighlighter::QSyntaxHighlighter;
    QColor text, heading, muted, faint, accent, code, well;

protected:
    void highlightBlock(const QString &text) override;
};

// Markdown (GitHub dialect) shown as it reads, in a read-only text area: headings, lists, tables,
// pictures, $math$. The text itself is edited and saved by TextFile; nothing goes back from here.
class Preview : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(QVariantMap colors READ colors WRITE setColors NOTIFY colorsChanged)   // and `size`, body px

public:
    explicit Preview(QObject *parent = nullptr);

    QQuickTextDocument *document() const { return m_document; }
    void setDocument(QQuickTextDocument *document);
    QVariantMap colors() const { return m_colors; }
    void setColors(const QVariantMap &c);

    Q_INVOKABLE void show(const QString &markdown, const QUrl &folder);
    Q_INVOKABLE void fitImages();              // after the column's width changes

signals:
    void documentChanged();
    void colorsChanged();

private:
    QTextDocument *doc() const;
    void render();
    int headingPx(int level) const;
    void styleBlock(const QTextBlock &b);
    MathRenderer::Style mathStyle(const QTextBlock &b) const;
    void drawMath(const QTextBlock &b);        // $…$ → pictures (those already rendered)
    void drawAllMath();

    QPointer<QQuickTextDocument> m_document;
    QPointer<Decorator> m_decorator;
    QVariantMap m_colors;
    QString m_markdown;
    QUrl m_folder;
    int m_bodyPx = 14;
    QHash<QString, QSize> m_pictures;          // sizes as read from disk, by path
    MathRenderer m_math;
};

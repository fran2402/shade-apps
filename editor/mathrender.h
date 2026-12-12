#pragma once

#include <QColor>
#include <QHash>
#include <QImage>
#include <QList>
#include <QObject>
#include <QSet>
#include <QString>
#include <QTextFormat>

// LaTeX math in markdown: $inline$ and $$display$$ (the pandoc / Obsidian rules: an opening $ is
// not followed by a space, a closing $ is not preceded by one nor followed by a digit, \$ is a
// literal dollar). In the document a formula is an image whose format keeps the source.
namespace Math {
constexpr int Tex = QTextFormat::UserProperty + 10;       // QString: the formula, without $
constexpr int Display = QTextFormat::UserProperty + 11;   // bool: written as $$…$$
constexpr int Pad = QTextFormat::UserProperty + 12;       // no-break spaces around a display
                                                          // formula: Qt Quick draws a line of only
                                                          // an image at x 0, ignoring centring

struct Span {
    int start = 0;       // of the opening $
    int length = 0;      // through the closing $
    QString tex;
    bool display = false;
};
// spans in text; `blocked` (same length, may be empty) marks characters no span may touch (code)
QList<Span> find(const QString &text, const QList<bool> &blocked = {});
QString source(const QString &tex, bool display);         // back to $…$ / $$…$$
}

// Renders formulas with the installed TeX (latex + dvipng), off the GUI thread in child
// processes, cached in memory and in ~/.cache/shade-apps/math. The image is drawn at 2× and
// padded so that, laid out with the alignment it carries (text "align"), the formula's baseline
// sits on the text's.
class MathRenderer : public QObject
{
    Q_OBJECT
public:
    explicit MathRenderer(QObject *parent = nullptr);

    struct Style {
        QColor color;
        int px = 14;         // body text size
        int descent = 3;     // the body font's descent, px
    };
    static constexpr int Scale = 2;

    // the image if it is ready; otherwise starts it (ready() follows) and returns a null image.
    // *failed is set when TeX could not typeset it.
    QImage get(const QString &tex, bool display, const Style &style, bool *failed = nullptr);
    static QString key(const QString &tex, bool display, const Style &style);

signals:
    void ready();

private:
    struct Job { QString key, tex; bool display; Style style; };
    void pump();
    void run(const Job &job);
    void finish(const Job &job, const QImage &image);
    QString cacheDir() const;

    QHash<QString, QImage> m_images;
    QSet<QString> m_failed, m_queued;
    QList<Job> m_queue;
    int m_running = 0;
};

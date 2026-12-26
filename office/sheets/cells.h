#pragma once

#include "office.h"

#include <QColor>
#include <QJsonArray>
#include <QQuickPaintedItem>
#include <QQuickTextDocument>
#include <QSyntaxHighlighter>

// The part of a sheet that is in view, painted: the cells and the letters and numbers at its edges.
// It stands on glass: a cell without a color of its own has none, and black text is the window's text.
// Lengths are the sheet's own pixels times `zoom`; what lies in the frozen rows and columns doesn't
// scroll. at() says what is under a point, edgeX() and edgeY() where a place in the sheet is on screen.
class Cells : public QQuickPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(Office *office MEMBER m_office NOTIFY changed)
    Q_PROPERTY(double scrollX MEMBER m_x NOTIFY changed)
    Q_PROPERTY(double scrollY MEMBER m_y NOTIFY changed)
    Q_PROPERTY(double zoom MEMBER m_zoom NOTIFY changed)
    Q_PROPERTY(double headW READ headW NOTIFY windowChanged2)
    Q_PROPERTY(double headH READ headH NOTIFY windowChanged2)
    Q_PROPERTY(QVariantList chosen MEMBER m_chosen NOTIFY changed)         // ranges: [r0, c0, r1, c1]
    Q_PROPERTY(QString family MEMBER m_family NOTIFY changed)
    Q_PROPERTY(QColor ink MEMBER m_ink NOTIFY changed)
    Q_PROPERTY(QColor faint MEMBER m_faint NOTIFY changed)
    Q_PROPERTY(QColor line MEMBER m_line NOTIFY changed)
    Q_PROPERTY(QColor accent MEMBER m_accent NOTIFY changed)
    Q_PROPERTY(QColor head MEMBER m_head NOTIFY changed)
    Q_PROPERTY(double sheetW READ sheetW NOTIFY windowChanged2)
    Q_PROPERTY(double sheetH READ sheetH NOTIFY windowChanged2)
    Q_PROPERTY(double frozenX READ frozenX NOTIFY windowChanged2)
    Q_PROPERTY(double frozenY READ frozenY NOTIFY windowChanged2)
    Q_PROPERTY(int revision READ revision NOTIFY windowChanged2)

public:
    explicit Cells(QQuickItem *parent = nullptr);
    void paint(QPainter *p) override;
    double headW() const;
    double headH() const;
    double sheetW() const { return m_right; }
    double sheetH() const { return m_bottom; }
    double frozenX() const { return m_fx; }
    double frozenY() const { return m_fy; }
    int revision() const { return m_revision; }
    Q_INVOKABLE QVariantMap at(double x, double y) const;      // what (cell, col, row, all), r, c, border (the column or row whose edge it is)
    Q_INVOKABLE double edgeX(double x) const;
    Q_INVOKABLE double edgeY(double y) const;
    Q_INVOKABLE QRectF cell(int r, int c) const;                // its place in the sheet; empty: not in view
    Q_INVOKABLE QVariantMap view() const { return {{QStringLiteral("lines"), m_lines}, {QStringLiteral("headings"), m_heads}, {QStringLiteral("frozen"), m_fr > 0 || m_fc > 0}}; }
    Q_INVOKABLE static QColor shade(QColor c);                  // a fill as it stands on glass
    Q_INVOKABLE static QColor readable(QColor c, const QColor &ground, const QColor &ink);

signals:
    void changed();
    void windowChanged2();

private:
    struct Line { int i; double at, size; };
    struct Cell {
        int r = 0, c = 0, align = 0, v = 2, indent = 0, rotation = 0, icon = -1, icons = 0, spark = -1, vs = 0;
        QString text, font;
        QColor ink, fill, bar;
        double part = 0, size = 11;
        QJsonArray edges[4];
        bool number = false, bold = false, italic = false, underline = false, strike = false, wrap = false, shrink = false, comment = false, filter = false, link = false;
        int check = -1;
    };
    void read();
    void pane(QPainter *p, const QRectF &clip, double ox, double oy, bool frozenCols, bool frozenRows);
    void text(QPainter *p, const Cell &c, const QRectF &box, const QRectF &room);
    static int find(const QList<Line> &l, double at);

    QPointer<Office> m_office;
    double m_x = 0, m_y = 0, m_zoom = 1, m_right = 0, m_bottom = 0, m_fx = 0, m_fy = 0;
    QVariantList m_chosen;
    QString m_family;
    QColor m_ink, m_faint, m_line, m_accent, m_head;
    QList<Line> m_rows, m_cols;
    QHash<int, Line> m_row, m_col;
    QList<Cell> m_cells;
    QHash<quint64, int> m_at;                   // a cell's place in m_cells
    struct Merge { int r0, c0, r1, c1; QRectF rect; };
    QList<Merge> m_merges;
    QHash<quint64, int> m_merged;               // every merged cell in view → m_merges
    QJsonArray m_sparks;
    bool m_lines = true, m_heads = true;
    int m_fr = 0, m_fc = 0, m_revision = 0;
};

// A chart as the engine draws it, in the window's colors: what is black, white or gray there becomes
// the text, the ground and the lines here.
class Drawing : public QQuickPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QVariantList prims MEMBER m_prims NOTIFY changed)
    Q_PROPERTY(double drawnW MEMBER m_w NOTIFY changed)
    Q_PROPERTY(double drawnH MEMBER m_h NOTIFY changed)
    Q_PROPERTY(QString family MEMBER m_family NOTIFY changed)
    Q_PROPERTY(QColor ink MEMBER m_ink NOTIFY changed)

public:
    explicit Drawing(QQuickItem *parent = nullptr);
    void paint(QPainter *p) override;
    static void draw(QPainter *p, const QJsonArray &prims, const QString &family, const QColor &ink);

signals:
    void changed();

private:
    QVariantList m_prims;
    double m_w = 1, m_h = 1;
    QString m_family;
    QColor m_ink;
};

// Colors the cells a formula refers to, as they are outlined in the sheet.
class FormulaInk : public QSyntaxHighlighter
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickTextDocument *document READ quickDocument WRITE setQuickDocument NOTIFY changed)
    Q_PROPERTY(QVariantList refs READ refs WRITE setRefs NOTIFY changed)
    Q_PROPERTY(QVariantList colors READ colors WRITE setColors NOTIFY changed)

public:
    explicit FormulaInk(QObject *parent = nullptr) : QSyntaxHighlighter(parent) {}
    QQuickTextDocument *quickDocument() const { return m_doc; }
    void setQuickDocument(QQuickTextDocument *d) { m_doc = d; setDocument(d ? d->textDocument() : nullptr); emit changed(); }
    QVariantList refs() const { return m_refs; }
    void setRefs(const QVariantList &r) { m_refs = r; rehighlight(); emit changed(); }
    QVariantList colors() const { return m_colors; }
    void setColors(const QVariantList &c) { m_colors = c; rehighlight(); emit changed(); }

signals:
    void changed();

protected:
    void highlightBlock(const QString &text) override;

private:
    QQuickTextDocument *m_doc = nullptr;
    QVariantList m_refs, m_colors;
};

#pragma once

#include "office.h"

#include <QPainterPath>
#include <QTimer>

// Where the picture is looked at from: the canvas point in the item's corner, and the size of one of
// its pixels there. A new one is on the screen at once, with the old picture moved to where it belongs,
// until the engine has drawn the new one.
class View : public QQuickItem
{
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(Office *office MEMBER m_office NOTIFY viewChanged)
    Q_PROPERTY(QPointF origin MEMBER m_origin NOTIFY viewChanged)
    Q_PROPERTY(qreal zoom MEMBER m_zoom NOTIFY viewChanged)

public:
    using QQuickItem::QQuickItem;

signals:
    void viewChanged();

protected:
    QPointer<Office> m_office;
    QPointF m_origin;
    qreal m_zoom = 1;
};

// The picture itself (`what`: canvas), or the outline of what is selected (ants), which `phase` lets march.
class Easel : public View
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString what MEMBER m_what NOTIFY viewChanged)
    // how far the document grew to the left and up so far: its canvas point 0, 0 was at `corner` when it
    // was opened. What is drawn is asked for in places that stay, so that the picture stands still
    Q_PROPERTY(QPointF corner MEMBER m_corner NOTIFY viewChanged)
    Q_PROPERTY(int phase MEMBER m_phase NOTIFY phaseChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    // what the papers ([[x, y, w, h], …]) look like where the picture isn't there yet: a color, "" when
    // something shines through them, null as long as nothing of one was seen
    Q_PROPERTY(QVariantList papers MEMBER m_papers NOTIFY papersChanged)
    Q_PROPERTY(QVariantList grounds READ grounds NOTIFY groundsChanged)

public:
    explicit Easel(QQuickItem *parent = nullptr);
    ~Easel() override;
    bool ready() const { return !m_image.isNull(); }
    QVariantList grounds() const { return m_grounds; }
    static constexpr int Phases = 8;
    Q_INVOKABLE bool keep(const QString &path) const { return !m_image.isNull() && m_image.save(path, "PNG"); }

signals:
    void phaseChanged();
    void readyChanged();
    void papersChanged();
    void groundsChanged();

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &now, const QRectF &was) override;
    void itemChange(ItemChange change, const ItemChangeData &data) override;
    QSGNode *updatePaintNode(QSGNode *, UpdatePaintNodeData *) override;

private:
    struct Look { QPointF origin; qreal zoom = 0; QSizeF size; };
    void ask();
    void arrived(const QString &key);
    void letGo(Office *o);
    void lookAtPapers();
    QVariantList m_papers, m_grounds;
    QPointer<Office> m_heard;
    QString m_what = QStringLiteral("canvas");
    QPointF m_corner;
    int m_phase = 0;
    QString m_showing, m_wanted;        // keys: what is on the screen, what is on its way
    Look m_shown, m_asked;
    bool m_stale = false, m_fresh = false;
    int m_serial = 0;
    QImage m_image;
};

// What the tool in hand draws over it: outlines, points, frames, what is being dragged. Always as thin
// on the screen, however close the picture is.
class Marks : public QQuickPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(Office *office MEMBER m_office NOTIFY lookChanged)
    Q_PROPERTY(QPointF origin MEMBER m_origin NOTIFY lookChanged)
    Q_PROPERTY(qreal zoom MEMBER m_zoom NOTIFY lookChanged)
    Q_PROPERTY(qreal unit MEMBER m_unit NOTIFY lookChanged)
    Q_PROPERTY(QColor accent MEMBER m_accent NOTIFY lookChanged)
    Q_PROPERTY(QColor ink MEMBER m_ink NOTIFY lookChanged)
    // of the lines that show what is in line, and what is written on their labels
    Q_PROPERTY(QColor guide MEMBER m_guide NOTIFY lookChanged)
    Q_PROPERTY(QColor guideInk MEMBER m_guideInk NOTIFY lookChanged)
    Q_PROPERTY(QFont font MEMBER m_font NOTIFY lookChanged)
    Q_PROPERTY(qreal trail MEMBER m_trail NOTIFY lookChanged)
    Q_PROPERTY(QRectF caret READ caret NOTIFY caretChanged)
    Q_PROPERTY(QRectF chosen READ chosen NOTIFY chosenChanged)      // the frame of what is selected, on the canvas

public:
    explicit Marks(QQuickItem *parent = nullptr);
    void paint(QPainter *p) override;
    QRectF caret() const { return m_caret; }
    QRectF chosen() const { return m_chosen; }

signals:
    void lookChanged();
    void caretChanged();
    void chosenChanged();

private:
    void read();
    QPointF at(const QJsonValue &v) const;
    QPainterPath path(const QString &svg) const;
    void frame(QPainter &p, const QPolygonF &corners) const;
    static QColor edge();
    void gap(QPainter &p, const QPointF &a, const QPointF &b) const;
    QPointer<Office> m_office, m_heard;
    QPointF m_origin;
    qreal m_zoom = 1, m_unit = 1, m_trail = 0;
    QColor m_accent, m_ink, m_guide, m_guideInk;
    QFont m_font;
    QRectF m_caret, m_chosen;
    QJsonObject m_what;
};

// One of the two rulers: a step with its number at least 60 px apart, finer ones between them. What is
// selected is marked on it.
class Ruler : public QQuickPaintedItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool upright MEMBER m_upright NOTIFY lookChanged)
    Q_PROPERTY(qreal start MEMBER m_start NOTIFY lookChanged)       // the canvas place at its beginning
    Q_PROPERTY(qreal zoom MEMBER m_zoom NOTIFY lookChanged)
    Q_PROPERTY(qreal per MEMBER m_per NOTIFY lookChanged)           // pixels in one of its units
    Q_PROPERTY(qreal unit MEMBER m_unit NOTIFY lookChanged)
    Q_PROPERTY(QList<qreal> span MEMBER m_span NOTIFY lookChanged)
    Q_PROPERTY(QColor ink MEMBER m_ink NOTIFY lookChanged)
    Q_PROPERTY(QColor tick MEMBER m_tick NOTIFY lookChanged)
    Q_PROPERTY(QColor accent MEMBER m_accent NOTIFY lookChanged)
    Q_PROPERTY(QFont font MEMBER m_font NOTIFY lookChanged)

public:
    explicit Ruler(QQuickItem *parent = nullptr) : QQuickPaintedItem(parent) { connect(this, &Ruler::lookChanged, this, [this] { update(); }); }
    void paint(QPainter *p) override;

signals:
    void lookChanged();

private:
    bool m_upright = false;
    qreal m_start = 0, m_zoom = 1, m_per = 1, m_unit = 1;
    QList<qreal> m_span;
    QColor m_ink, m_tick, m_accent;
    QFont m_font;
};

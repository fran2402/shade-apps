#pragma once

#include "office.h"

#include <QPointer>
#include <QQuickItem>
#include <qqmlregistration.h>

// The sound of a piece of media as a shape, at any zoom. The engine sends the peaks once ("peaks",
// two 16-bit numbers per 1/187.5 s); this draws those between `from` and `from + span` seconds.
class Wave : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(Office *office MEMBER m_office NOTIFY askedChanged)
    Q_PROPERTY(int item MEMBER m_item NOTIFY askedChanged)
    Q_PROPERTY(int stream MEMBER m_stream NOTIFY askedChanged)
    Q_PROPERTY(qreal from MEMBER m_from NOTIFY shapeChanged)
    Q_PROPERTY(qreal span MEMBER m_span NOTIFY shapeChanged)
    Q_PROPERTY(bool backwards MEMBER m_backwards NOTIFY shapeChanged)
    Q_PROPERTY(qreal gain MEMBER m_gain NOTIFY shapeChanged)           // how much louder than recorded, as a factor
    Q_PROPERTY(bool standing MEMBER m_standing NOTIFY shapeChanged)    // on its foot, not around the middle
    Q_PROPERTY(QColor color MEMBER m_color NOTIFY shapeChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)

public:
    explicit Wave(QQuickItem *parent = nullptr);
    ~Wave() override;
    bool ready() const { return !m_peaks.isNull(); }

signals:
    void askedChanged();
    void shapeChanged();
    void readyChanged();

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &now, const QRectF &was) override;
    QSGNode *updatePaintNode(QSGNode *, UpdatePaintNodeData *) override;

private:
    void again();
    QPointer<Office> m_office, m_told;       // the one asked for, the one that was asked
    QMetaObject::Connection m_heard;
    QString m_watched;
    QImage m_peaks;
    QColor m_color = Qt::white;
    qreal m_from = 0, m_span = 1, m_gain = 1;
    int m_item = 0, m_stream = 0;
    bool m_backwards = false, m_standing = false;
};

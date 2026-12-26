#pragma once

#include "office.h"

#include <QImage>
#include <QMap>
#include <QPointer>
#include <QQuickItem>
#include <qqmlregistration.h>

// One channel of a source as a shape, from the whole of it down to the single sample. The engine sends the
// lowest and highest sample of each 256 once ("wave"), and of 64, 8 or 1 of them ("fine", in tiles) where
// that is looked at closer. This draws samples `from` to `from + span` over its width.
class Wave : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(Office *office MEMBER m_office NOTIFY askedChanged)
    Q_PROPERTY(int epoch MEMBER m_epoch NOTIFY askedChanged)
    Q_PROPERTY(int source MEMBER m_source NOTIFY askedChanged)          // 0: none
    Q_PROPERTY(int channel MEMBER m_channel NOTIFY askedChanged)
    Q_PROPERTY(QString live MEMBER m_live NOTIFY askedChanged)          // a picture that comes by itself instead: what is being recorded
    Q_PROPERTY(qreal from MEMBER m_from NOTIFY shapeChanged)
    Q_PROPERTY(qreal span MEMBER m_span NOTIFY shapeChanged)
    Q_PROPERTY(qreal gain MEMBER m_gain NOTIFY shapeChanged)            // a factor
    Q_PROPERTY(QVariantList envelope MEMBER m_envelope NOTIFY shapeChanged)     // [[0 … 1 of the width, dB]], on top of the gain
    Q_PROPERTY(QColor color MEMBER m_color NOTIFY shapeChanged)

public:
    explicit Wave(QQuickItem *parent = nullptr);
    ~Wave() override;

signals:
    void askedChanged();
    void shapeChanged();

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &now, const QRectF &was) override;
    QSGNode *updatePaintNode(QSGNode *, UpdatePaintNodeData *) override;

private:
    static constexpr int Tile = 8192;           // blocks in a tile (engine/src/waves.rs)
    void again();
    void look();                                // which tiles are needed now
    void forget();
    qreal ratio() const;
    QPointer<Office> m_office, m_told;
    QMetaObject::Connection m_heard;
    QString m_key, m_live;
    QImage m_whole;
    int m_block = 0;                            // samples in a block of the tiles; 0: the whole is close enough
    QMap<int, QString> m_keys;                  // the tiles asked for
    QMap<int, QImage> m_tiles;
    QColor m_color = Qt::white;
    QVariantList m_envelope;
    qreal m_from = 0, m_span = 1, m_gain = 1;
    int m_epoch = 0, m_source = 0, m_channel = 0;
};

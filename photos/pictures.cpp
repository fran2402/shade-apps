#include "pictures.h"

#include <QClipboard>
#include <QGuiApplication>
#include <QImageReader>

bool Pictures::copy(const QString &path)
{
    QImageReader r(path);
    r.setAutoTransform(true);
    const QImage img = r.read();
    if (img.isNull())
        return false;
    QGuiApplication::clipboard()->setImage(img);
    return true;
}

QVariantMap Pictures::size(const QString &path)
{
    QImageReader r(path);
    r.setAutoTransform(true);
    QSize s = r.size();
    if (r.transformation() & QImageIOHandler::TransformationRotate90)
        s.transpose();
    return {{QStringLiteral("width"), s.width()}, {QStringLiteral("height"), s.height()}};
}

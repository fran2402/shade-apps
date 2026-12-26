#pragma once

#include <QObject>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// What Photos asks of a picture file beyond showing it. Editing is shade-develop's.
class Pictures : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    Q_INVOKABLE static bool copy(const QString &path);         // the picture itself, to the clipboard
    Q_INVOKABLE static QVariantMap size(const QString &path);  // { width, height }, upright
};

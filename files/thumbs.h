#pragma once

#include <QQuickAsyncImageProvider>
#include <QThreadPool>

// image://thumb/<width px>/<mtime>/<percent-encoded path>: the first page of a document (MuPDF)
// or a picture, scaled to the width, made on worker threads. The mtime makes a changed file new.
class ThumbProvider : public QQuickAsyncImageProvider
{
public:
    ThumbProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_pool;
};

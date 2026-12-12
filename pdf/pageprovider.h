#pragma once

#include <QQuickAsyncImageProvider>
#include <QThreadPool>

// image://page/<doc key>/<page>/<scale × 1000>/<revision>[/dark]
// Renders off the GUI thread; the revision in the URL makes an annotated page reload, /dark
// recolours it (grey, inverted, the paper transparent).
class PageProvider : public QQuickAsyncImageProvider
{
public:
    PageProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_pool;
};

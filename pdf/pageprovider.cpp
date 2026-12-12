#include "pageprovider.h"
#include "pdfdocument.h"

#include <QRunnable>

namespace {

// Ctrl+R in the reader, like zathura's recolor: grey, inverted (paper black, ink light), and the
// black that the paper becomes made transparent so the glass shows through. Not only exact black:
// a short ramp up from it, or anti-aliased edges would leave a dark halo around the text.
QImage darken(const QImage &src)
{
    constexpr int ramp = 28;                  // inverted brightness (0–255) that is fully opaque
    QImage out = src.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    for (int y = 0; y < out.height(); ++y) {
        auto *px = reinterpret_cast<QRgb *>(out.scanLine(y));
        for (int x = 0; x < out.width(); ++x) {
            const QRgb c = px[x];
            const int v = 255 - (qRed(c) * 299 + qGreen(c) * 587 + qBlue(c) * 114) / 1000;
            const int a = v >= ramp ? 255 : v * 255 / ramp;
            const int g = v * a / 255;        // premultiplied
            px[x] = qRgba(g, g, g, a);
        }
    }
    return out;
}

class PageResponse : public QQuickImageResponse, public QRunnable
{
public:
    PageResponse(const QString &id) : m_id(id) { setAutoDelete(false); }

    QQuickTextureFactory *textureFactory() const override
    {
        return QQuickTextureFactory::textureFactoryForImage(m_image);
    }

    void run() override
    {
        const QStringList parts = m_id.split(QLatin1Char('/'));
        if (parts.size() >= 3) {
            if (PdfDocument *doc = PdfDocument::byKey(parts[0]))
                m_image = doc->render(parts[1].toInt(), qBound(0.02, parts[2].toInt() / 1000.0, 12.0));
            if (parts.value(4) == QLatin1String("dark") && !m_image.isNull())
                m_image = darken(m_image);
        }
        emit finished();
    }

private:
    QString m_id;
    QImage m_image;
};

} // namespace

PageProvider::PageProvider()
{
    m_pool.setMaxThreadCount(qMax(2, QThread::idealThreadCount() / 2));
}

QQuickImageResponse *PageProvider::requestImageResponse(const QString &id, const QSize &)
{
    auto *r = new PageResponse(id);
    m_pool.start(r);
    return r;
}

#include "thumbs.h"

#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QProcess>
#include <QRunnable>
#include <QThread>
#include <QUrl>

extern "C" {
#include <mupdf/fitz.h>
}

namespace {

const QStringList kDocuments = {QStringLiteral("pdf"), QStringLiteral("epub"), QStringLiteral("xps"),
                                QStringLiteral("oxps"), QStringLiteral("cbz"), QStringLiteral("fb2"),
                                QStringLiteral("mobi"), QStringLiteral("docx"), QStringLiteral("xlsx"),
                                QStringLiteral("pptx"), QStringLiteral("hwpx"), QStringLiteral("svg")};
const QStringList kMedia = {QStringLiteral("mp4"), QStringLiteral("mkv"), QStringLiteral("webm"), QStringLiteral("mov"),
                            QStringLiteral("avi"), QStringLiteral("m4v"), QStringLiteral("mpg"), QStringLiteral("mpeg"),
                            QStringLiteral("wmv"), QStringLiteral("flv"), QStringLiteral("ogv"), QStringLiteral("mp3"),
                            QStringLiteral("flac"), QStringLiteral("m4a"), QStringLiteral("ogg"), QStringLiteral("opus")};

QImage documentPage(const QString &path, int width, int number)
{
    QImage out;
    fz_context *ctx = fz_new_context(nullptr, nullptr, 32 << 20);
    if (!ctx)
        return out;
    fz_document *doc = nullptr;
    fz_page *page = nullptr;
    fz_pixmap *pix = nullptr;
    fz_var(doc);
    fz_var(page);
    fz_var(pix);
    const QByteArray p = QFile::encodeName(path);
    fz_try(ctx)
    {
        fz_register_document_handlers(ctx);
        doc = fz_open_document(ctx, p.constData());
        page = fz_load_page(ctx, doc, number);
        const fz_rect b = fz_bound_page(ctx, page);
        const float scale = width / qMax(1.0f, b.x1 - b.x0);
        pix = fz_new_pixmap_from_page(ctx, page, fz_scale(scale, scale), fz_device_rgb(ctx), 0);
        const QImage view(pix->samples, pix->w, pix->h, int(pix->stride), QImage::Format_RGB888);
        out = view.copy();
    }
    fz_always(ctx)
    {
        fz_drop_pixmap(ctx, pix);
        fz_drop_page(ctx, page);
        fz_drop_document(ctx, doc);
    }
    fz_catch(ctx) out = QImage();
    fz_drop_context(ctx);
    return out;
}

// a frame a few seconds in (or the first, for a short clip); for music, the cover. ffmpeg if it's there.
QImage still(const QString &path, int width)
{
    for (const char *at : {"3", "0"}) {
        QProcess p;
        p.start(QStringLiteral("ffmpeg"), {QStringLiteral("-v"), QStringLiteral("error"), QStringLiteral("-ss"), QString::fromLatin1(at),
                                           QStringLiteral("-i"), path, QStringLiteral("-frames:v"), QStringLiteral("1"),
                                           QStringLiteral("-vf"), QStringLiteral("scale=%1:-2").arg(width & ~1),
                                           QStringLiteral("-f"), QStringLiteral("image2pipe"), QStringLiteral("-c:v"), QStringLiteral("png"), QStringLiteral("-")});
        if (!p.waitForFinished(15000)) {
            p.kill();
            p.waitForFinished(1000);
            return {};
        }
        QImage img;
        if (img.loadFromData(p.readAllStandardOutput(), "PNG"))
            return img;
    }
    return {};
}

QImage picture(const QString &path, int width)
{
    QImageReader r(path);
    r.setAutoTransform(true);
    const QSize s = r.size();
    if (s.isValid() && s.width() > width)
        r.setScaledSize(QSize(width, qMax(1, s.height() * width / s.width())));
    return r.read();
}

class Response : public QQuickImageResponse, public QRunnable
{
public:
    explicit Response(const QString &id) : m_id(id) { setAutoDelete(false); }
    QQuickTextureFactory *textureFactory() const override
    {
        return QQuickTextureFactory::textureFactoryForImage(m_image);
    }
    void run() override
    {
        const int a = m_id.indexOf(QLatin1Char('/')), b = m_id.indexOf(QLatin1Char('/'), a + 1);
        if (a > 0 && b > a) {
            const int width = qBound(16, m_id.left(a).toInt(), 2400);
            const QString path = QUrl::fromPercentEncoding(m_id.mid(b + 1).toUtf8());
            const QString suffix = QFileInfo(path).suffix().toLower();
            // the date can carry a page: "1766700000000.4"
            const int page = m_id.mid(a + 1, b - a - 1).section(QLatin1Char('.'), 1, 1).toInt();
            m_image = kDocuments.contains(suffix) ? documentPage(path, width, page)
                    : kMedia.contains(suffix) ? still(path, width) : picture(path, width);
        }
        emit finished();
    }

private:
    QString m_id;
    QImage m_image;
};

} // namespace

ThumbProvider::ThumbProvider()
{
    m_pool.setMaxThreadCount(qMax(2, QThread::idealThreadCount() / 2));
}

QQuickImageResponse *ThumbProvider::requestImageResponse(const QString &id, const QSize &)
{
    auto *r = new Response(id);
    m_pool.start(r);
    return r;
}

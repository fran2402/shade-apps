#include "tileproxy.h"

#include <QBuffer>
#include <QDir>
#include <QNetworkAccessManager>
#include <QNetworkDiskCache>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QUrl>
#include <QWebEngineUrlRequestJob>
#include <QWebEngineUrlScheme>
#include <QWebEngineUrlSchemeHandler>
#include <QtWebEngineQuick/QQuickWebEngineProfile>

namespace {

const QByteArray Scheme = QByteArrayLiteral("shade-proxy");
const QStringList Hosts { QStringLiteral("view.eumetsat.int") };

class Handler : public QWebEngineUrlSchemeHandler
{
public:
    explicit Handler(QObject *parent) : QWebEngineUrlSchemeHandler(parent), m_net(new QNetworkAccessManager(this))
    {
        // a satellite frame never changes once made: keep them, so going back to the layer is instant
        auto *cache = new QNetworkDiskCache(m_net);
        cache->setCacheDirectory(QDir::homePath() + QStringLiteral("/.cache/shade-weather/proxy"));
        cache->setMaximumCacheSize(200 * 1024 * 1024);
        m_net->setCache(cache);
    }

    void requestStarted(QWebEngineUrlRequestJob *job) override
    {
        // shade-proxy:https://host/path?query
        const QUrl target(job->requestUrl().toString(QUrl::FullyEncoded).mid(Scheme.size() + 1), QUrl::StrictMode);
        if (!target.isValid() || target.scheme() != QLatin1String("https") || !Hosts.contains(target.host())) {
            job->fail(QWebEngineUrlRequestJob::RequestDenied);
            return;
        }
        QNetworkRequest req(target);
        req.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::PreferCache);
        req.setTransferTimeout(20000);
        QNetworkReply *reply = m_net->get(req);
        // the job goes away if the page drops the tile: the reply with it
        connect(job, &QObject::destroyed, reply, &QNetworkReply::abort);
        connect(reply, &QNetworkReply::finished, this, [job, reply] {
            reply->deleteLater();
            if (reply->error() == QNetworkReply::OperationCanceledError)
                return;
            if (reply->error() != QNetworkReply::NoError) {
                job->fail(QWebEngineUrlRequestJob::RequestFailed);
                return;
            }
            // the page is another origin (qrc:): it may read this
            job->setAdditionalResponseHeaders({ { QByteArrayLiteral("Access-Control-Allow-Origin"), QByteArrayLiteral("*") } });
            auto *body = new QBuffer(job);
            body->setData(reply->readAll());
            job->reply(reply->header(QNetworkRequest::ContentTypeHeader).toByteArray().split(';').first(), body);
        });
    }

private:
    QNetworkAccessManager *m_net;
};

} // namespace

void TileProxy::registerScheme()
{
    QWebEngineUrlScheme s(Scheme);
    s.setSyntax(QWebEngineUrlScheme::Syntax::Path);
    s.setFlags(QWebEngineUrlScheme::SecureScheme | QWebEngineUrlScheme::CorsEnabled | QWebEngineUrlScheme::FetchApiAllowed);
    QWebEngineUrlScheme::registerScheme(s);
}

void TileProxy::install()
{
    QQuickWebEngineProfile *profile = QQuickWebEngineProfile::defaultProfile();
    profile->installUrlSchemeHandler(Scheme, new Handler(profile));
}

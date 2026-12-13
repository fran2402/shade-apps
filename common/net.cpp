#include "net.h"

#include <QCoreApplication>
#include <QDir>
#include <QNetworkAccessManager>
#include <QNetworkDiskCache>
#include <QNetworkRequest>
#include <QQmlEngine>
#include <QQmlNetworkAccessManagerFactory>
#include <QStandardPaths>
#include <QThread>

namespace {

class Nam : public QNetworkAccessManager
{
public:
    Nam(const QByteArray &agent, QObject *parent) : QNetworkAccessManager(parent), m_agent(agent) {}

protected:
    QNetworkReply *createRequest(Operation op, const QNetworkRequest &original, QIODevice *data) override
    {
        QNetworkRequest req(original);
        req.setHeader(QNetworkRequest::UserAgentHeader, m_agent);
        // tiles never change under their address (a radar frame has its own): take the cached
        // copy when there is one; anything else (forecasts) follows the server's cache headers
        const QString path = req.url().path();
        if (path.endsWith(QLatin1String(".png")) || path.endsWith(QLatin1String(".jpg")) || path.contains(QLatin1String("/tile/")))
            req.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::PreferCache);
        return QNetworkAccessManager::createRequest(op, req, data);
    }

private:
    QByteArray m_agent;
};

class Factory : public QQmlNetworkAccessManagerFactory
{
public:
    Factory(const QString &dir, const QByteArray &agent) : m_dir(dir), m_agent(agent) {}

    QNetworkAccessManager *create(QObject *parent) override
    {
        auto *nam = new Nam(m_agent, parent);
        auto *cache = new QNetworkDiskCache(nam);
        // one folder per thread: the image loader and the engine each get a manager, and two
        // disk caches must not share a folder
        const bool main = QThread::currentThread() == QCoreApplication::instance()->thread();
        cache->setCacheDirectory(m_dir + (main ? QStringLiteral("/main") : QStringLiteral("/images")));
        cache->setMaximumCacheSize((main ? 32ll : 768ll) * 1024 * 1024);
        nam->setCache(cache);
        return nam;
    }

private:
    QString m_dir;
    QByteArray m_agent;
};

} // namespace

void Shade::network(QQmlEngine &engine, const char *appName)
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
                        + QLatin1Char('/') + QString::fromLatin1(appName) + QStringLiteral("/net");
    QDir().mkpath(dir);
    const QByteArray agent = QByteArray(appName) + "/" + QCoreApplication::applicationVersion().toLatin1()
                             + " (shade desktop; Qt " + qVersion() + ")";
    engine.setNetworkAccessManagerFactory(new Factory(dir, agent));
}

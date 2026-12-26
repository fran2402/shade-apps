#pragma once

#include "layout.h"

#include <QImage>
#include <QObject>
#include <QQuickAsyncImageProvider>
#include <QThreadPool>
#include <QVariant>
#include <QtQml/qqmlregistration.h>
#include <memory>

struct fz_context;
struct fz_document;

// The document that is about to be printed, for the preview: how many pages, how large each is (mm),
// and the pages as pictures: image://leaf/<key>/<page>/<px wide>[/gray]. PDF, pictures, text and
// what else MuPDF reads. A document that can't be read still prints: count is 0 then.
class Pages : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY changed)
    Q_PROPERTY(QString key READ key NOTIFY changed)
    Q_PROPERTY(int count READ count NOTIFY changed)
    Q_PROPERTY(QVariantList sizes READ sizes NOTIFY changed)       // [{w, h}], mm
    Q_PROPERTY(bool pdf READ pdf NOTIFY changed)                   // a PDF already
    Q_PROPERTY(bool locked READ locked NOTIFY changed)             // wants a password

public:
    using QObject::QObject;
    ~Pages() override;
    QString source() const { return m_source; }
    void setSource(const QString &path);
    QString key() const { return m_key; }
    int count() const { return m_sizes.size(); }
    QVariantList sizes() const { return m_sizes; }
    bool pdf() const { return m_pdf; }
    bool locked() const { return m_locked; }

    // what each side of paper will have on it (layout.h). `sizes`: of a document that isn't there yet
    Q_INVOKABLE QVariantList plan(const QVariantMap &how, const QVariantList &sizes = {}) const { return layOut(sizes.isEmpty() ? m_sizes : sizes, how); }
    Q_INVOKABLE QString saveAs(const QString &path, const QVariantMap &how) const { return arrange(m_source, path, how); }

    // `from` (anything MuPDF reads) as a PDF at `to`, laid out by `how` (layout.h), and besides:
    //   gray      without color
    //   upright   for a printer: every side upright, one that lies turned a quarter clockwise
    //   asIs      only choose and order the pages: links and notes stay what they are
    // Safe on any thread. "" or what went wrong; what was at `to` stays unless all went well
    static QString arrange(const QString &from, const QString &to, const QVariantMap &how);

    struct Doc;
    static std::shared_ptr<Doc> byKey(const QString &key);

signals:
    void changed();

private:
    QString m_source, m_key;
    QVariantList m_sizes;
    bool m_locked = false, m_pdf = false;
};

class LeafProvider : public QQuickAsyncImageProvider
{
public:
    LeafProvider() { m_pool.setMaxThreadCount(2); }
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &) override;

private:
    QThreadPool m_pool;
};

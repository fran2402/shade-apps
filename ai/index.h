#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QSqlDatabase>
#include <QStringList>
#include <QVector>
#include <functional>

// The index behind "search by meaning" and "ask across apps": files, notes, mail and pictures (by
// their tags), cut into
// chunks, each turned into a vector by the embedding model (Settings → Local AI). It lives in
// ~/.local/share/shade/ai/index.db; only shade-ai writes it.
class Index
{
public:
    Index();
    bool open();
    QString error() const { return m_error; }

    using Progress = std::function<void(const QString &stage, int done, int total)>;
    // bring files under `roots` and the mail up to date (only what changed since last time)
    bool update(const QStringList &roots, int mailMonths, const Progress &progress);
    bool updateFiles(const QStringList &roots, const Progress &progress, int maxFiles = 20000);
    bool updateMail(int months, const Progress &progress);

    // the documents closest to the question: one hit per document, best first
    QJsonArray search(const QString &query, int k, const QString &under = {}, const QStringList &kinds = {});
    QJsonObject stats();
    void clear();

    // the embedding model (Ollama, localhost)
    QString embedModel() const { return m_model; }
    bool embed(const QStringList &texts, bool query, QVector<QVector<float>> &out);

private:
    struct Chunk { QString loc, text; };
    bool indexDoc(const QString &uri, const QString &kind, const QString &title, qint64 mtime, qint64 size,
                  const QJsonObject &meta, const QList<Chunk> &chunks);
    QList<Chunk> fileChunks(const QString &path, const QString &suffix) const;
    QStringList describePicture(const QString &path, const QString &model, const QString &cache);
    // a PDF with no text (a scan, a print file with its letters outlined): its first page, as the
    // vision model reads it ({about, tags}), kept in ~/.cache/shade-ai/scans
    QJsonObject describeScan(const QString &path, qint64 mtime, const QString &model);
    static QList<Chunk> cut(const QString &text, const QString &loc, int lineBase = 0);
    bool flush();

    QSqlDatabase m_db;
    QString m_model, m_error;
    // embedded in batches: chunks wait here with their document id
    struct Pending { qint64 doc; int n; QString loc, text; };
    QList<Pending> m_pending;
};

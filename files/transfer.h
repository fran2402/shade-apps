#pragma once

#include <QHash>
#include <QList>
#include <QString>
#include <QStringList>
#include <atomic>
#include <functional>

// Changing files, without a window: copying, moving, replacing and merging, and taking all of it
// back. FileOps runs these on a worker thread; tests/transfer_test.cpp runs them alone.
//
// Nothing is ever overwritten: what a file replaces goes to the trash first, and only once the new
// one is written whole. A move between drives deletes the original after its copy is on the disk.

// One change that was made, with what it takes to reverse it.
struct Step {
    enum Kind {
        Moved,        // from → to
        Appeared,     // to is new (a copy, a new folder, something restored)
        Vanished,     // from is in the trash, as to
        Mode          // from had the permissions `to` (octal) before
    };
    Kind kind;
    QString from, to;
};

struct Change {
    QString label;                 // "Move", "Rename" …: what Undo names
    QList<Step> steps;
};

struct TransferResult {
    QList<Step> steps;             // what was done, in order, also when it stopped half way
    QStringList created;           // the top-level results, to select
    QString problem;               // empty: everything worked
};

class Transfer
{
public:
    std::function<void(int filesTotal, qint64 bytesTotal)> onPlanned = [](int, qint64) {};
    std::function<void(int files, qint64 bytes)> onProgress = [](int, qint64) {};
    const std::atomic<bool> *cancel = nullptr;
    bool checkRoom = true;          // (the test turns it off, to fill a drive up while writing)

    // policy: source path → "keep" (both, the default) · "replace" · "merge" · "skip"
    TransferResult run(const QStringList &sources, const QString &dest, bool move, const QHash<QString, QString> &policy);
    // the opposite of these steps, last one first. Its result's steps undo that again (redo)
    TransferResult reverse(const QList<Step> &steps);
    // from[i] → to[i], all at once: names may be swapped among themselves
    TransferResult rename(const QStringList &from, const QStringList &to);

private:
    struct Unit { QString from, to; bool replace; };
    void expand(const QString &from, const QString &to, QList<Unit> &units, QStringList &emptied);
    bool place(const Unit &u, bool move, TransferResult &r);
    bool copyTree(const QString &from, const QString &to, bool sync, QString &problem);
    bool copyFile(const QString &from, const QString &to, bool sync, QString &problem);
    void measure(const QString &path, int &files, qint64 &bytes) const;
    bool cancelled() const { return cancel && cancel->load(); }

    int m_files = 0;
    qint64 m_bytes = 0;
};

namespace Files {
bool exists(const QString &path);                                 // a broken link is there too
QString freeName(const QString &dir, const QString &name);        // "report.pdf" → "report (2).pdf"
bool remove(const QString &path);
bool renameTo(const QString &from, const QString &to);            // same drive only; never over anything
bool toTrash(const QString &path, QString *where);
QString trashInfo(const QString &trashed);                        // its .trashinfo
}

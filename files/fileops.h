#pragma once

#include <QElapsedTimer>
#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QPointer>
#include <QThread>
#include <QSettings>
#include <QTimer>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>
#include <atomic>
#include "transfer.h"

// Everything done to files, and what the side panels list: places, drives, phones (KDE Connect),
// tags and the trash. Copies and moves run one at a time on a worker thread, with progress.
class FileOps : public QObject
{
    Q_OBJECT
    QML_NAMED_ELEMENT(Ops)
    QML_SINGLETON

    Q_PROPERTY(QVariantList places READ places NOTIFY placesChanged)
    Q_PROPERTY(QVariantList drives READ drives NOTIFY drivesChanged)
    Q_PROPERTY(QVariantList linked READ linked NOTIFY drivesChanged)    // network / cloud mounts: [{ name, path, icon, detail, free, total }]
    Q_PROPERTY(QVariantList roots READ roots NOTIFY drivesChanged)      // [{ path, name, icon, remote }]: where a path bar starts
    Q_PROPERTY(QVariantList phones READ phones NOTIFY phonesChanged)
    Q_PROPERTY(QVariantList tags READ tags NOTIFY tagsChanged)          // [{ name, color, count }]
    Q_PROPERTY(QString trashPath READ trashPath CONSTANT)
    Q_PROPERTY(int trashCount READ trashCount NOTIFY trashChanged)
    Q_PROPERTY(bool clipboardHasFiles READ clipboardHasFiles NOTIFY clipboardChanged)
    Q_PROPERTY(bool clipboardCut READ clipboardCut NOTIFY clipboardChanged)

    // what Ctrl+Z and Ctrl+Shift+Z would do ("Move", "Rename" …; empty: nothing)
    Q_PROPERTY(QString undoText READ undoText NOTIFY historyChanged)
    Q_PROPERTY(QString redoText READ redoText NOTIFY historyChanged)

    // the running job (copy, move, compress, extract)
    Q_PROPERTY(bool busy READ busy NOTIFY jobChanged)
    Q_PROPERTY(QString jobKind READ jobKind NOTIFY jobChanged)          // copying · moving · compressing · extracting · undoing · redoing
    Q_PROPERTY(QString jobName READ jobName NOTIFY jobChanged)          // what: "figures/", "3 items"
    Q_PROPERTY(QString jobDest READ jobDest NOTIFY jobChanged)          // where to
    Q_PROPERTY(int jobDone READ jobDone NOTIFY jobProgress)
    Q_PROPERTY(int jobTotal READ jobTotal NOTIFY jobProgress)           // files; 0: unknown
    Q_PROPERTY(double jobFraction READ jobFraction NOTIFY jobProgress)  // -1: unknown
    Q_PROPERTY(int jobEta READ jobEta NOTIFY jobProgress)               // seconds; -1: unknown
    Q_PROPERTY(int queued READ queued NOTIFY jobChanged)

public:
    explicit FileOps(QObject *parent = nullptr);
    ~FileOps() override;

    QVariantList places() const;
    QVariantList drives() const { return m_drives; }
    QVariantList linked() const { return m_linked; }
    QVariantList roots() const;
    QVariantList phones() const { return m_phones; }
    QVariantList tags() const;
    QString trashPath() const;
    int trashCount() const { return m_trashCount; }
    bool clipboardHasFiles() const;
    bool clipboardCut() const;
    QString undoText() const { return m_undo.isEmpty() ? QString() : m_undo.last().label; }
    QString redoText() const { return m_redo.isEmpty() ? QString() : m_redo.last().label; }
    bool busy() const { return m_running; }
    QString jobKind() const { return m_job.kind; }
    QString jobName() const { return m_job.label; }
    QString jobDest() const { return m_job.destLabel; }
    int jobDone() const { return m_done; }
    int jobTotal() const { return m_total; }
    double jobFraction() const;
    int jobEta() const;
    int queued() const { return m_queue.size(); }

    // the window is about to show (it may have been built long before): what other windows saved
    // since, and from now on keep an eye on drives and phones
    Q_INVOKABLE void wake();

    // opening
    Q_INVOKABLE void open(const QStringList &paths);
    Q_INVOKABLE QVariantList appsFor(const QString &path);              // [{ id, name, isDefault }]
    Q_INVOKABLE void openWith(const QString &appId, const QStringList &paths);
    Q_INVOKABLE void setDefaultApp(const QString &appId, const QString &path);  // for files of its kind
    Q_INVOKABLE QStringList recent() const;                             // files opened lately, here or in other apps
    Q_INVOKABLE void terminal(const QString &dir);

    // changing
    Q_INVOKABLE QString rename(const QString &path, const QString &newName);   // "" or the error
    Q_INVOKABLE QString makeFolder(const QString &dir, const QString &name);   // the new path ("" failed)
    Q_INVOKABLE QString makeFile(const QString &dir, const QString &name);
    Q_INVOKABLE QString freeName(const QString &dir, const QString &name) const;
    Q_INVOKABLE bool trash(const QStringList &paths);
    Q_INVOKABLE bool restore(const QStringList &trashed);
    Q_INVOKABLE bool deleteForever(const QStringList &paths);
    Q_INVOKABLE void emptyTrash();
    // names that are taken in destDir: [{ path, name, isDir, canMerge, size, modified, there: { size, modified } }]
    Q_INVOKABLE QVariantList conflicts(const QStringList &paths, const QString &destDir) const;
    // policy: path → "keep" (both, the default) · "replace" · "merge" · "skip"
    Q_INVOKABLE void copy(const QStringList &paths, const QString &destDir, const QVariantMap &policy = {});
    Q_INVOKABLE void move(const QStringList &paths, const QString &destDir, const QVariantMap &policy = {});
    Q_INVOKABLE void duplicate(const QStringList &paths);
    Q_INVOKABLE void link(const QStringList &paths, const QString &destDir);   // symbolic links
    Q_INVOKABLE QString renameMany(const QStringList &from, const QStringList &to);   // full paths; "" or the error
    // options: name (without the ending), format (zip · 7z · tar.gz · tar.xz · tar.zst), password (zip, 7z)
    Q_INVOKABLE void compress(const QStringList &paths, const QVariantMap &options);
    // destDir empty: beside it. An archive that wants a password: → passwordNeeded
    Q_INVOKABLE void extract(const QString &archive, const QString &destDir = {}, const QString &password = {});
    Q_INVOKABLE void undo();
    Q_INVOKABLE void redo();
    Q_INVOKABLE void cancelJob();
    Q_INVOKABLE bool isArchive(const QString &path) const;

    // clipboard: files (as file managers exchange them) and plain text
    Q_INVOKABLE void toClipboard(const QStringList &paths, bool cut);
    Q_INVOKABLE QStringList clipboardPaths() const;
    Q_INVOKABLE void clearClipboard();                                  // a cut pastes once
    Q_INVOKABLE void copyText(const QString &text);

    // phones
    Q_INVOKABLE void refreshPhones();
    Q_INVOKABLE void sendToPhone(const QString &id, const QStringList &paths);
    Q_INVOKABLE void browsePhone(const QString &id);                    // mount (KDE Connect sftp) → phoneOpened

    // places
    Q_INVOKABLE void pin(const QString &dir);
    Q_INVOKABLE void unpin(const QString &dir);
    Q_INVOKABLE bool isPinned(const QString &dir) const;
    Q_INVOKABLE void setPinIcon(const QString &dir, const QString &icon);
    // drives (UDisks2; object: from drives) → opened(path), or error()
    Q_INVOKABLE void mountDrive(const QString &object);
    Q_INVOKABLE void unlockDrive(const QString &object, const QString &passphrase);
    Q_INVOKABLE void releaseDrive(const QString &object, bool eject);
    // a server (GVfs): sftp://, smb://, ftp://, dav:// … → opened(path), serverAsks, or serverFailed
    Q_INVOKABLE void connectServer(const QString &address, const QString &user, const QString &password);
    Q_INVOKABLE void answerServer(int choice);                          // 1 … (0: cancel)
    Q_INVOKABLE void disconnectMount(const QString &path);              // a linked folder
    Q_INVOKABLE QVariantMap volume(const QString &path) const;   // { free, total, device }

    // tags
    Q_INVOKABLE QStringList tagsOf(const QString &path) const;
    Q_INVOKABLE void setTag(const QStringList &paths, const QString &tag, bool on);
    Q_INVOKABLE QStringList tagged(const QString &tag) const;

    // a look inside
    Q_INVOKABLE void measure(const QString &dir);              // → measured()
    Q_INVOKABLE QString readHead(const QString &path, int maxBytes = 12000) const;   // text files only
    Q_INVOKABLE void peekArchive(const QString &path);         // → archivePeeked(path, its files as a tree)
    Q_INVOKABLE void highlight(const QString &path);           // → highlighted(path, rich text in nvim's colours)
    // { owner, group, mode (0 … 0777), canChange, created, accessed, modified, target, mime, location, name }
    Q_INVOKABLE QVariantMap details(const QString &path) const;
    // inside: also everything in these folders (read and write as given; entering a folder follows reading)
    Q_INVOKABLE void setMode(const QStringList &paths, int mode, bool inside);
    Q_INVOKABLE void checksum(const QString &path, const QString &algorithm);   // md5 · sha1 · sha256 · sha512 → checksumReady
    Q_INVOKABLE int pages(const QString &path) const;          // of a PDF, EPUB …; 0: not a document
    Q_INVOKABLE QString permissions(const QString &path) const;
    Q_INVOKABLE QString trashOrigin(const QString &trashed) const;
    // the repository a path is in → gitInfo(path, { root, name, host, branch, ahead, behind, hash,
    // subject, author, when (s), url: the path on GitHub / GitLab }); {} outside one
    Q_INVOKABLE void gitInfo(const QString &path);

public slots:
    void refreshDrives();

signals:
    void placesChanged();
    void drivesChanged();
    void phonesChanged();
    void tagsChanged();
    void trashChanged();
    void clipboardChanged();
    void jobChanged();
    void jobProgress();
    void measured(const QString &path, qint64 bytes, int files);
    void archivePeeked(const QString &path, const QString &listing);
    void highlighted(const QString &path, const QString &html);   // html empty: nvim couldn't
    void gitInfoReady(const QString &path, const QVariantMap &info);
    void phoneOpened(const QString &path);
    void opened(const QString &path);                 // a drive or a server, ready
    void unlockFailed(const QString &object, const QString &message);
    void serverAsks(const QString &question, const QStringList &choices);
    void serverFailed(const QString &message);
    void passwordNeeded(const QString &archive, const QString &destDir, bool wrong);
    void checksumReady(const QString &path, const QString &algorithm, const QString &hex);   // hex empty: unreadable
    void historyChanged();
    void error(const QString &message);
    void finished(const QString &kind, const QStringList &created);    // a job's new paths

private:
    struct Job {
        QString kind, label, destLabel;
        QStringList sources;
        QString dest;
        QHash<QString, QString> policy = {};
        Change change = {};                  // undoing · redoing
        QString password = {}, into = {};    // archives; into: the folder that was asked for ("": beside it)
    };
    void enqueue(Job job);
    void startNext();
    void runTransfer();
    void record(const QString &label, const QList<Step> &steps);   // done: can be undone
    void driveJob(const std::function<QString(QString *path)> &job, const QString &unlocking = {});
    void runArchive();
    void jobDone(bool ok, const QString &message, const QStringList &created);
    // tags and folders' own orders go along
    void followRename(const QString &from, const QString &to);
    void loadTags();
    void saveTags();
    void countTrash();

    QSettings m_settings;
    QFileSystemWatcher m_trashWatch;
    int m_trashCount = 0;
    QVariantList m_drives, m_linked, m_phones;
    QHash<QString, QVariantList> m_phoneDirs;    // phone id → [{ path, name }] once mounted
    bool m_drivesBusy = false;
    QPointer<QProcess> m_nvim;              // the highlight being made (one at a time: the newest wins)
    QTimer m_drivePoll;

    QHash<QString, QStringList> m_tags;           // tag → paths
    QStringList m_tagOrder;

    QList<Change> m_undo, m_redo;
    QPointer<QProcess> m_server;            // connecting

    QList<Job> m_queue;
    Job m_job;
    bool m_running = false;
    std::atomic<bool> m_cancel{false};      // the running job
    std::atomic<bool> m_closing{false};     // every worker: stop
    QList<QPointer<QThread>> m_threads;     // waited for on destruction (they use this object)
    int m_done = 0, m_total = 0;
    qint64 m_bytes = 0, m_bytesTotal = 0;
    QElapsedTimer m_clock;
};

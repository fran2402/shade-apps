#pragma once

#include <QAbstractListModel>
#include <QRegularExpression>
#include <QDateTime>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QHash>
#include <QPointer>
#include <QProcess>
#include <QThread>
#include <QSet>
#include <QSettings>
#include <QTimer>
#include <QtQml/qqmlregistration.h>
#include <atomic>

// What one view shows: a folder, a search under it, or a given list of files (a tag). Sorted
// folders first, names in natural order; selection, git status and the folder's changes on disk
// are kept here, so the views only draw. In a folder, a subfolder can be expanded in place: its
// files follow it as rows one level deeper (depth), sorted among themselves.
class FolderModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString path READ path NOTIFY pathChanged)            // the folder (search: where it looks)
    Q_PROPERTY(QString mode READ mode NOTIFY pathChanged)            // "folder" · "search" · "list"
    Q_PROPERTY(QString title READ title NOTIFY pathChanged)          // a list's name (the tag)
    Q_PROPERTY(QString query READ query NOTIFY pathChanged)
    Q_PROPERTY(QString error READ error NOTIFY pathChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY searchingChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY showHiddenChanged)
    // file name patterns ("*.pdf"); folders always show. Empty: every file (a chooser's filter)
    Q_PROPERTY(QStringList nameFilters READ nameFilters WRITE setNameFilters NOTIFY nameFiltersChanged)
    // what a search is narrowed to: { kind (folder document image video audio archive code), days (changed
    // within), min, max (bytes), where ("names" · "contents"; else both) }; empty: everything. With a
    // filter a search needs no words
    Q_PROPERTY(QVariantMap filter READ filter WRITE setFilter NOTIFY filterChanged)
    // the order: each folder can have its own (kept in the settings), the others share one
    Q_PROPERTY(QString sortKey READ sortKey NOTIFY sortChanged)      // name size modified created kind git · given (a list, as it came)
    Q_PROPERTY(bool descending READ descending NOTIFY sortChanged)
    Q_PROPERTY(bool foldersFirst READ foldersFirst NOTIFY sortChanged)
    // true (again in every folder entered): sortBy() is for this folder only; turned off: the order
    // is every folder's that has none of its own; turned on again: they get theirs back
    Q_PROPERTY(bool justHere READ justHere WRITE setJustHere NOTIFY sortChanged)
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(int selectedCount READ selectedCount NOTIFY selectionChanged)
    Q_PROPERTY(qint64 selectedSize READ selectedSize NOTIFY selectionChanged)
    Q_PROPERTY(QString branch READ branch NOTIFY gitChanged)         // empty outside a repository
    Q_PROPERTY(int gitChanges READ gitChanges NOTIFY gitChanged)

public:
    enum Role {
        NameRole = Qt::UserRole + 1, PathRole, DirRole, IsDirRole, IsLinkRole, HiddenRole, SizeRole,
        ModifiedRole, KindRole, MimeRole, IconRole, GitRole, SelectedRole, InContentsRole,
        DepthRole, ExpandedRole, RepoRole, BranchRole
    };

    explicit FolderModel(QObject *parent = nullptr);
    ~FolderModel() override;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString path() const { return m_path; }
    QString mode() const { return m_mode; }
    QString title() const { return m_title; }
    QString query() const { return m_query; }
    QString error() const { return m_error; }
    bool searching() const { return m_searching > 0; }
    bool showHidden() const { return m_showHidden; }
    void setShowHidden(bool on);
    QStringList nameFilters() const { return m_nameFilters; }
    void setNameFilters(const QStringList &globs);
    QVariantMap filter() const { return m_filter; }
    void setFilter(const QVariantMap &filter);
    QString sortKey() const { return m_order.key; }
    bool descending() const { return m_order.descending; }
    bool foldersFirst() const { return m_order.foldersFirst; }
    bool justHere() const { return m_justHere; }
    void setJustHere(bool on);
    // (search results and tags are only sorted, nothing is kept)
    Q_INVOKABLE void sortBy(const QString &key, bool descending, bool foldersFirst);
    Q_INVOKABLE void reloadOrder();                       // another window may have changed it
    static void moveOrders(QSettings &settings, const QString &from, const QString &to);   // a folder was renamed
    int count() const { return m_items.size(); }
    int selectedCount() const { return m_selected.size(); }
    qint64 selectedSize() const;
    QString branch() const { return m_branch; }
    int gitChanges() const { return m_gitChanges; }

    Q_INVOKABLE bool setFolder(const QString &path);
    // ordered: shown in the order given, until another is chosen
    Q_INVOKABLE void setList(const QStringList &paths, const QString &title, bool ordered = false);
    Q_INVOKABLE void search(const QString &query);        // empty: back to the folder
    Q_INVOKABLE void refresh();
    // a folder's row opened in place (a folder's own listing only); collapseAll: every one shut
    Q_INVOKABLE void setExpanded(int row, bool on);
    Q_INVOKABLE void collapseAll();

    Q_INVOKABLE QVariantMap get(int row) const;
    Q_INVOKABLE int indexOf(const QString &path) const;
    Q_INVOKABLE QVariantMap info(const QString &path) const;   // like get(), for any path (the folder itself)
    Q_INVOKABLE QString gitState(const QString &path) const;   // modified, untracked, ignored, clean…

    // how: 0 just this one · 1 toggle it · 2 the range from the last one picked
    Q_INVOKABLE void select(int row, int how);
    Q_INVOKABLE void selectPaths(const QStringList &paths);
    Q_INVOKABLE void selectAll();
    Q_INVOKABLE void clearSelection();
    Q_INVOKABLE void invertSelection();
    Q_INVOKABLE int selectMatching(const QString &pattern);      // "*.pdf; img_*": how many match
    // the rubber band: these rows, and what was selected before it began (kept: selectedPaths() then)
    Q_INVOKABLE void selectRows(const QList<int> &rows, const QStringList &kept);
    Q_INVOKABLE QStringList selectedPaths() const;
    Q_INVOKABLE int firstSelected() const;

signals:
    void pathChanged();
    void searchingChanged();
    void showHiddenChanged();
    void nameFiltersChanged();
    void filterChanged();
    void sortChanged();
    void countChanged();
    void selectionChanged();
    void gitChanged();
    void relisted();               // listed again (a change on disk): views keep their place

public:
    struct Item {
        QString name, path, dir, kind, mime, icon, git;
        QString repo, branch;                      // a repository's own folder: github · gitlab · git, its branch
        bool isDir = false, isLink = false, hidden = false, inContents = false;
        int depth = 0;                             // levels below the folder (expanded subfolders)
        qint64 size = 0;
        QDateTime modified, created;
    };

private:
    void list();
    QList<Item> listDir(const QString &dir, int depth, QStringList &watched) const;
    void apply(QList<Item> items, bool keepSelection);   // items filtered and sorted already
    bool passes(const Item &it) const;                   // the name filters
    void sortItems(QList<Item> &items) const;
    void resort();
    struct Order {
        QString key = QStringLiteral("name");
        bool descending = false, foldersFirst = true;
        bool operator==(const Order &o) const { return key == o.key && descending == o.descending && foldersFirst == o.foldersFirst; }
    };
    Order sharedOrder() const;
    Order orderOf(const QString &dir) const;
    void keepShared(const Order &o);
    void keepOwn(const Order &o);
    void takeOrder(const Order &o);                      // without sorting yet
    void markSelection();
    void runGit();
    void applyGit();
    QString gitCode(const QString &path, bool isDir) const;
    void watch(const QString &dir);
    void watchDirs(const QStringList &dirs);

    QString m_path, m_mode = QStringLiteral("folder"), m_title, m_query, m_error;
    QStringList m_listPaths;
    bool m_showHidden = false;
    QStringList m_nameFilters;
    QVariantMap m_filter;
    QList<QRegularExpression> m_filterRes;
    QSettings m_settings;
    Order m_order, m_sharedBefore;                // the shared one, as it was when justHere was turned off
    bool m_justHere = true;
    QList<Item> m_items;
    QSet<QString> m_selected;
    int m_anchor = -1;
    QSet<QString> m_expanded;                     // folders open in place (kept while collapsed above)

    QFileSystemWatcher m_watch;
    QTimer m_relist;

    // search: names walked on a worker thread, contents by ripgrep
    std::atomic<int> m_searchGen{0};
    QPointer<QThread> m_walker;             // the name search; waited for on destruction
    int m_searching = 0;
    QProcess *m_rg = nullptr;
    QList<Item> m_found;

    // git
    QProcess *m_git = nullptr;
    QTimer m_gitDelay;
    QString m_gitRoot, m_branch;
    QHash<QString, QString> m_gitStatus;       // repo-relative path → porcelain code (dirs end in /)
    int m_gitChanges = 0;
};

// one file's row data, as the model lists it (also for single paths: tags, search hits)
FolderModel::Item describe(const QFileInfo &fi);

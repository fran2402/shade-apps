#pragma once

#include <QFileSystemWatcher>
#include <QLockFile>
#include <QObject>
#include <QPointer>
#include <QQuickTextDocument>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <memory>

// The file behind the text area. What was read is written back: the same encoding, byte order mark,
// line ends and last line; where that can't be (mixed line ends), `inexact` says so before anything is saved.
// Nothing is written to the file but by save(); unsaved text is kept in a draft, so a crash,
// a logout or closing an untitled window loses none of it.
class TextFile : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    Q_PROPERTY(int cursorPosition READ cursorPosition WRITE setCursorPosition NOTIFY cursorPositionChanged)
    Q_PROPERTY(int line READ line NOTIFY cursorPositionChanged)
    Q_PROPERTY(int column READ column NOTIFY cursorPositionChanged)
    Q_PROPERTY(int lines READ lines NOTIFY statsChanged)
    Q_PROPERTY(int characters READ characters NOTIFY statsChanged)
    Q_PROPERTY(int words READ words NOTIFY statsChanged)

    Q_PROPERTY(QUrl fileUrl READ fileUrl NOTIFY fileChanged)
    Q_PROPERTY(bool untitled READ untitled NOTIFY fileChanged)
    Q_PROPERTY(QString fileName READ fileName NOTIFY fileChanged)
    Q_PROPERTY(QUrl folder READ folder NOTIFY fileChanged)
    Q_PROPERTY(QString folderName READ folderName NOTIFY fileChanged)      // with ~ for home
    // by its name (a new text: yes), until it is said otherwise
    Q_PROPERTY(bool markdown READ markdown WRITE setMarkdown NOTIFY markdownChanged)
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)          // another with every change of the text
    Q_PROPERTY(QString encoding READ encoding WRITE setEncoding NOTIFY formatChanged)
    Q_PROPERTY(QString lineEnd READ lineEnd WRITE setLineEnd NOTIFY formatChanged)   // LF · CRLF · CR
    Q_PROPERTY(bool inexact READ inexact NOTIFY formatChanged)

    Q_PROPERTY(bool modified READ modified NOTIFY modifiedChanged)
    Q_PROPERTY(bool changedOnDisk READ changedOnDisk NOTIFY diskChanged)   // by another program, with edits here
    Q_PROPERTY(bool missing READ missing NOTIFY diskChanged)               // deleted or moved away
    Q_PROPERTY(bool restored READ restored NOTIFY restoredChanged)         // this text came from a draft

    Q_PROPERTY(QString query READ query WRITE setQuery NOTIFY searchChanged)
    Q_PROPERTY(bool matchCase READ matchCase WRITE setMatchCase NOTIFY searchChanged)
    Q_PROPERTY(int matchCount READ matchCount NOTIFY matchesChanged)

public:
    explicit TextFile(QObject *parent = nullptr);

    QQuickTextDocument *document() const { return m_document; }
    void setDocument(QQuickTextDocument *document);
    int cursorPosition() const { return m_cursorPosition; }
    void setCursorPosition(int p);
    int line() const;
    int column() const;
    int lines() const;
    int characters() const;
    int words() const { return m_words; }

    QUrl fileUrl() const { return m_path.isEmpty() ? QUrl() : QUrl::fromLocalFile(m_path); }
    bool untitled() const { return m_path.isEmpty(); }
    QString fileName() const;
    QUrl folder() const;
    QString folderName() const;
    bool markdown() const { return m_markdown; }
    void setMarkdown(bool on);
    int revision() const { return m_revision; }
    QString encoding() const { return m_encoding; }
    void setEncoding(const QString &e);
    QString lineEnd() const { return m_lineEnd; }
    void setLineEnd(const QString &e);
    bool inexact() const { return m_inexact; }

    bool modified() const;
    bool changedOnDisk() const { return m_changedOnDisk; }
    bool missing() const { return m_missing; }
    bool restored() const { return m_restored; }

    QString query() const { return m_query; }
    void setQuery(const QString &q);
    bool matchCase() const { return m_matchCase; }
    void setMatchCase(bool on);
    int matchCount() const { return m_matches.size(); }

    // a file that isn't there yet opens empty, and saving makes it
    Q_INVOKABLE bool load(const QUrl &url);
    Q_INVOKABLE bool save();
    Q_INVOKABLE bool saveAs(const QUrl &url);
    Q_INVOKABLE bool overwrite();              // save over what another program wrote
    Q_INVOKABLE bool writePdf(const QString &path, bool formatted) const;   // black on white, to print; formatted: Markdown as the preview shows it
    Q_INVOKABLE void reload();                 // what is on disk, whatever was changed here (Ctrl+Z brings it back)
    Q_INVOKABLE QString text() const;
    Q_INVOKABLE void openWindow(const QStringList &args) const;    // one window per file: another shade-edit

    // drafts of windows without a file
    Q_INVOKABLE bool restoreUntitled(const QString &id = {});      // the newest that no window has open
    Q_INVOKABLE QVariantList drafts() const;                       // { id, title } of those, newest first
    Q_INVOKABLE void keepDraft();              // now, not in a moment
    Q_INVOKABLE void dropDraft();
    Q_INVOKABLE void discardRestored();        // the text as it was before the draft

    Q_INVOKABLE QStringList existing(const QStringList &paths) const;
    Q_INVOKABLE int linePosition(int line) const;

    Q_INVOKABLE int matchAt(int position) const;                   // index of the match starting there, or -1
    Q_INVOKABLE QVariantList matchesBetween(int from, int to) const;
    Q_INVOKABLE int nextMatch(int position, bool backwards) const; // its position, wrapping round; -1: none
    Q_INVOKABLE int replaceAll(const QString &with);

signals:
    void documentChanged();
    void cursorPositionChanged();
    void statsChanged();
    void fileChanged();
    void markdownChanged();
    void revisionChanged();
    void formatChanged();
    void modifiedChanged();
    void diskChanged();
    void restoredChanged();
    void searchChanged();
    void matchesChanged();
    void loaded();
    void error(const QString &message);

private:
    QTextDocument *doc() const;
    bool decode(const QByteArray &bytes, QString *text);
    QByteArray encode(const QString &text, bool *ok) const;
    void setText(const QString &text);         // a new document: nothing to undo
    void replaceText(const QString &text);     // one undoable step
    void watch();
    void checkDisk();
    void setDisk(bool changed, bool missing);
    void setRestored(bool on);
    void findMatches();
    void edited();

    QString draftDir() const;
    bool claimDraft(const QString &id);
    QJsonObject readDraft(const QString &id) const;

    QPointer<QQuickTextDocument> m_document;
    int m_cursorPosition = 0;
    int m_words = 0;
    int m_revision = 0;
    bool m_markdown = true;

    QString m_path;
    QByteArray m_diskHash;                     // of the file as this window last read or wrote it
    QString m_encoding = QStringLiteral("UTF-8");
    QString m_lineEnd = QStringLiteral("LF");
    bool m_inexact = false;
    bool m_changedOnDisk = false;
    bool m_missing = false;
    bool m_restored = false;
    bool m_loading = false;
    QFileSystemWatcher m_watcher;
    QTimer m_diskTimer, m_draftTimer, m_statsTimer;

    QString m_draftId;
    std::unique_ptr<QLockFile> m_draftLock;

    QString m_query;
    bool m_matchCase = false;
    QList<int> m_matches;
};

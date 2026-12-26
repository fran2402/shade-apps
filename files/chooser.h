#pragma once

#include <QObject>
#include <QStringList>
#include <QVariantList>

// shade-files as a file chooser (`--choose open|folder|save`, run by the portal in service.cpp):
// what is asked for, and the answer on stdout as one line of JSON ({"paths": […], "filter": i}).
// Exit code 0: chosen; 1: cancelled. Not choosing: mode is "".
class Chooser : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString mode MEMBER m_mode NOTIFY asked)          // "" · open · folder · save
    Q_PROPERTY(bool multiple MEMBER m_multiple NOTIFY asked)
    Q_PROPERTY(QString title MEMBER m_title NOTIFY asked)
    Q_PROPERTY(QString accept MEMBER m_accept NOTIFY asked)      // the button's word ("" = by mode)
    Q_PROPERTY(QString name MEMBER m_name NOTIFY asked)          // save: the suggested file name
    Q_PROPERTY(QVariantList filters MEMBER m_filters NOTIFY asked)   // [{name, globs: [...]}]
    Q_PROPERTY(int filter MEMBER m_filter NOTIFY filterChanged)

public:
    using QObject::QObject;
    QString m_mode, m_title, m_accept, m_name;
    bool m_multiple = false;
    QVariantList m_filters;
    int m_filter = 0;

    Q_INVOKABLE void done(const QStringList &paths);
    Q_INVOKABLE void cancel();

signals:
    void asked();              // set, once: a spare window learns it after it was built
    void filterChanged();

private:
    bool m_answered = false;
};

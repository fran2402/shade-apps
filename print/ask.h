#pragma once

#include <QCoreApplication>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QObject>
#include <QVariantMap>
#include <cstdio>

// What this window was started to ask (nothing: it is the Printers app). Two kinds of question:
//  · a document is there already (`file`): the window prints it itself, then quits;
//  · an app asks before it draws its pages (`prepare`): the answer goes to stdout as a line of JSON,
//    the service (service.cpp) gives it to the app and prints what comes back.
// Exit code 0: printed or answered, 1: canceled.
class Ask : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool prepare MEMBER prepare CONSTANT)
    Q_PROPERTY(QString file MEMBER file CONSTANT)
    Q_PROPERTY(QString title MEMBER title CONSTANT)
    Q_PROPERTY(QString app MEMBER app CONSTANT)                    // whose it is, by name; "" unknown
    Q_PROPERTY(QVariantMap settings MEMBER settings CONSTANT)      // what the app starts with (portal names)
    Q_PROPERTY(QVariantMap pageSetup MEMBER pageSetup CONSTANT)
    Q_PROPERTY(QVariantMap options MEMBER options CONSTANT)        // the portal's: has_current_page …
    Q_PROPERTY(bool active READ active CONSTANT)

public:
    using QObject::QObject;
    bool prepare = false, temporary = false;
    QString file, title, app;
    QVariantMap settings, pageSetup, options;
    bool active() const { return prepare || !file.isEmpty(); }

    Q_INVOKABLE void answer(const QVariantMap &a)
    {
        std::fputs(QJsonDocument(QJsonObject::fromVariantMap(a)).toJson(QJsonDocument::Compact).constData(), stdout);
        std::fputc('\n', stdout);
        std::fflush(stdout);
        leave(0);
    }
    Q_INVOKABLE void leave(int code)
    {
        if (temporary)
            QFile::remove(file);
        temporary = false;
        QCoreApplication::exit(code);
    }
};

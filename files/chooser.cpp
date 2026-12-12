#include "chooser.h"

#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <cstdio>

void Chooser::done(const QStringList &paths)
{
    if (m_answered)
        return;
    m_answered = true;
    const QJsonObject o{{QStringLiteral("paths"), QJsonArray::fromStringList(paths)},
                        {QStringLiteral("filter"), m_filter}};
    std::fputs(QJsonDocument(o).toJson(QJsonDocument::Compact).constData(), stdout);
    std::fputc('\n', stdout);
    std::fflush(stdout);
    QCoreApplication::exit(0);
}

void Chooser::cancel()
{
    if (m_answered)
        return;
    m_answered = true;
    QCoreApplication::exit(1);
}

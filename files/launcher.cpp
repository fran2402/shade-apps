// `shade-files [folder]`: asks the running service (service.cpp) for a window, which it has standing
// ready. This stays small (no Qt Quick) so that asking takes no time. Everything else, and a folder
// when the service can't be reached, goes to shade-files-window (main.cpp) itself.
#include "service.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QUrl>
#include <cstdio>
#include <unistd.h>

// typed in a terminal window? (stdin being a tty isn't enough: what the compositor starts has the
// console it was started from)
static bool inTerminal()
{
    const char *tty = ttyname(STDIN_FILENO);
    return tty && qstrncmp(tty, "/dev/pts/", 9) == 0;
}

static bool askService(const QString &path)
{
    QDBusMessage call = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.FileManager1"), QStringLiteral("/org/shade/Files"),
                                                       QStringLiteral("org.shade.Files"), QStringLiteral("Open"));
    call << path << qEnvironmentVariable("XDG_ACTIVATION_TOKEN");
    return QDBusConnection::sessionBus().call(call, QDBus::Block, 3000).type() == QDBusMessage::ReplyMessage;
}

int main(int argc, char *argv[])
{
    for (int i = 1; i < argc; ++i)
        if (qstrcmp(argv[i], "--service") == 0)
            return Service::run(argc, argv);

    QCoreApplication app(argc, argv);
    // a screenshot (Shade::screenshotHook) is of this very process
    const bool plain = argc == 1 || (argc == 2 && argv[1][0] != '-');
    const QByteArray window = QFile::encodeName(Service::windowProgram());
    if (plain) {
        // nothing named: from a terminal the folder it is in, otherwise the last one ("")
        QString path = argc == 2 ? QFile::decodeName(argv[1]) : inTerminal() ? QDir::currentPath() : QString();
        if (path.startsWith(QLatin1String("file:")))
            path = QUrl(path).toLocalFile();
        if (!path.isEmpty())
            path = QDir::cleanPath(QFileInfo(path).absoluteFilePath());
        if (!path.isEmpty() && inTerminal() && !QFileInfo::exists(path)) {
            std::fprintf(stderr, "shade-files: no such file or folder: %s\n", QFile::encodeName(path).constData());
            return 1;
        }
        if (!qEnvironmentVariableIsSet("SHADE_SHOT") && askService(path))
            return 0;
        if (!path.isEmpty())
            execl(window.constData(), window.constData(), QFile::encodeName(path).constData(), nullptr);
    }
    execv(window.constData(), argv);
    std::perror(window.constData());
    return 127;
}

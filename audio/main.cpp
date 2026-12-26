#include "app.h"

#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)
Q_IMPORT_QML_PLUGIN(ShadeOfficePlugin)

int main(int argc, char *argv[])
{
    return runOffice(argc, argv, {"shade-audio", "ShadeAudio", "Audio: record, edit, repair, mix and master sound; .scraft sessions and audio files",
                                  {"doc", "song", "sel", "history", "deck", "jobs", "print", "says", "clock", "meters", "analysis", "analyzing"}});
}

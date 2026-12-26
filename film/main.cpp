#include "app.h"

#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)
Q_IMPORT_QML_PLUGIN(ShadeOfficePlugin)

int main(int argc, char *argv[])
{
    return runOffice(argc, argv, {"shade-film", "ShadeFilm", "Video Editor: cut, grade, title and mix; .fcproj projects, videos, sounds, pictures and timelines of other editors",
                                  {"doc", "seq", "bins", "sel", "switches", "source", "clip", "fade", "mixer", "jobs", "says", "clock", "meters"}});
}

#include "app.h"

#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)
Q_IMPORT_QML_PLUGIN(ShadeOfficePlugin)

int main(int argc, char *argv[])
{
    return runOffice(argc, argv, {"shade-slides", "ShadeSlides", "Slides: presentations, .pptx and what else DeckCraft reads",
                                  {"doc", "deck", "slides", "slide", "objects", "comments", "sel", "tool", "show", "format", "colors"}});
}

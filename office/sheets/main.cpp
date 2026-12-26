#include "app.h"

#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)
Q_IMPORT_QML_PLUGIN(ShadeOfficePlugin)

int main(int argc, char *argv[])
{
    return runOffice(argc, argv, {"shade-sheets", "ShadeSheets", "Sheets: spreadsheets, .xlsx, .csv and what else GridCraft reads",
                                  {"doc", "sel", "look", "stats", "editing", "sheets", "objects", "charts", "images", "comments", "names", "undrawn", "rules"}});
}

#include "app.h"
#include "native.h"

#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)
Q_IMPORT_QML_PLUGIN(ShadeOfficePlugin)

int main(int argc, char *argv[])
{
    return runOffice(argc, argv, {"shade-studio", "ShadeStudio", "Studio: pixels and shapes on the same layers; .pcraft, .psd, photos, .svg, .ai and .pdf",
                                  studioKeys()});
}

#include "app.h"

#include <QtQml/qqmlextensionplugin.h>

Q_IMPORT_QML_PLUGIN(ShadePlugin)
Q_IMPORT_QML_PLUGIN(ShadeOfficePlugin)

extern "C" const unsigned char *so_font(size_t i, size_t *len);

int main(int argc, char *argv[])
{
    return runOffice(argc, argv, {"shade-write", "ShadeWrite", "Writer: documents, .docx and what else WordCraft reads",
                                  {"doc", "pages", "caret", "sel", "para", "format", "letters", "section", "table", "outline", "figures", "cites",
                                   "sources", "words", "comments", "changes", "styles", "place", "find"}, so_font});
}

#pragma once

#include <QString>

// `shade-files --service`: FileManager1, the file chooser portal and shade-files' own windows, on
// the session bus (service.cpp)
namespace Service {
int run(int argc, char **argv);
QString windowProgram();        // shade-files-window, next to this program
}

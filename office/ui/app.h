#pragma once

#include <QStringList>
#include <cstddef>
#include <functional>

class QQmlApplicationEngine;

struct OfficeApp {
    const char *name;           // shade-write
    const char *uri;            // ShadeWrite: its module, with a Main.qml
    const char *about;
    QStringList keys;           // the parts of the state its engine sends
    const unsigned char *(*font)(size_t i, size_t *len) = nullptr;     // the fonts its engine brings along, one after another
};
int runOffice(int argc, char *argv[], const OfficeApp &what);

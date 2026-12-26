#pragma once

#include <QString>
#include <QVariantList>

// Drives and partitions through UDisks2 (system bus). Every call blocks: on a worker thread only.
namespace Volumes {
// what isn't mounted, and what is known of what is: [{ object, path ("" not mounted), name, total,
// device, encrypted (locked), removable, system }]
QVariantList scan();
// each returns the error ("" worked); path: where the volume is then
QString mount(const QString &object, QString *path);
QString unlock(const QString &object, const QString &passphrase, QString *path);
// unmounts it; eject: everything on its drive, and the drive is ejected or switched off
QString release(const QString &object, bool eject);
}

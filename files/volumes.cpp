#include "volumes.h"

#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QMap>

using Interfaces = QMap<QString, QVariantMap>;
using Objects = QMap<QString, Interfaces>;

static const QString kService = QStringLiteral("org.freedesktop.UDisks2");
static const QString kBlock = QStringLiteral("org.freedesktop.UDisks2.Block");
static const QString kFilesystem = QStringLiteral("org.freedesktop.UDisks2.Filesystem");
static const QString kEncrypted = QStringLiteral("org.freedesktop.UDisks2.Encrypted");
static const QString kDrive = QStringLiteral("org.freedesktop.UDisks2.Drive");
static const QString kLoop = QStringLiteral("org.freedesktop.UDisks2.Loop");

static QString say(const char *t) { return QCoreApplication::translate("Volumes", t); }

static QDBusMessage call(const QString &object, const QString &interface, const char *method, const QVariantList &args, int timeout = 120000)
{
    QDBusMessage m = QDBusMessage::createMethodCall(kService, object, interface, QString::fromLatin1(method));
    m.setArguments(args);
    m.setInteractiveAuthorizationAllowed(true);          // the password dialog, for a drive that needs one
    return QDBusConnection::systemBus().call(m, QDBus::Block, timeout);
}

static Objects objects()
{
    Objects all;
    const QDBusMessage r = QDBusConnection::systemBus().call(
        QDBusMessage::createMethodCall(kService, QStringLiteral("/org/freedesktop/UDisks2"),
                                       QStringLiteral("org.freedesktop.DBus.ObjectManager"), QStringLiteral("GetManagedObjects")), QDBus::Block, 5000);
    if (r.type() != QDBusMessage::ReplyMessage || r.arguments().isEmpty())
        return all;
    const QDBusArgument arg = r.arguments().constFirst().value<QDBusArgument>();
    arg.beginMap();
    while (!arg.atEnd()) {
        QDBusObjectPath path;
        Interfaces ifs;
        arg.beginMapEntry();
        arg >> path >> ifs;
        arg.endMapEntry();
        all.insert(path.path(), ifs);
    }
    arg.endMap();
    return all;
}

static QString pathOf(const QVariant &v) { return v.value<QDBusObjectPath>().path(); }
static QString bytesOf(const QVariant &v)
{
    QByteArray b = v.toByteArray();
    while (b.endsWith('\0'))
        b.chop(1);
    return QString::fromUtf8(b);
}

static QStringList mountsOf(const Interfaces &o)
{
    QStringList out;
    const QVariant v = o.value(kFilesystem).value(QStringLiteral("MountPoints"));
    for (const QByteArray &m : v.canConvert<QDBusArgument>() ? qdbus_cast<QByteArrayList>(v) : v.value<QByteArrayList>())
        out.append(bytesOf(m));
    return out;
}

// the partition an unlocked volume lies in ("" for an ordinary one)
static QString backing(const Interfaces &o)
{
    const QString b = pathOf(o.value(kBlock).value(QStringLiteral("CryptoBackingDevice")));
    return b == QLatin1String("/") ? QString() : b;
}

static QString driveOf(const Objects &all, const QString &object)
{
    const Interfaces o = all.value(object);
    const QString b = backing(o);
    return pathOf((b.isEmpty() ? o : all.value(b)).value(kBlock).value(QStringLiteral("Drive")));
}

QVariantList Volumes::scan()
{
    QVariantList out;
    const Objects all = objects();
    for (auto it = all.begin(); it != all.end(); ++it) {
        const QVariantMap block = it->value(kBlock);
        const QString usage = block.value(QStringLiteral("IdUsage")).toString();
        const bool crypto = usage == QLatin1String("crypto") && it->contains(kEncrypted);
        if (block.value(QStringLiteral("HintIgnore")).toBool() || !(crypto || (usage == QLatin1String("filesystem") && it->contains(kFilesystem))))
            continue;
        if (crypto && pathOf(it->value(kEncrypted).value(QStringLiteral("CleartextDevice"))) != QLatin1String("/"))
            continue;                                  // unlocked: its contents are an entry of their own
        const QVariantMap drive = all.value(driveOf(all, it.key())).value(kDrive);
        const QString bus = drive.value(QStringLiteral("ConnectionBus")).toString();
        const bool removable = drive.value(QStringLiteral("Removable")).toBool() || bus == QLatin1String("usb") || bus == QLatin1String("sdio");
        const QString device = bytesOf(block.value(QStringLiteral("Device"))).section(QLatin1Char('/'), -1);
        QString name = block.value(QStringLiteral("HintName")).toString();
        if (name.isEmpty())
            name = block.value(QStringLiteral("IdLabel")).toString();
        if (name.isEmpty())
            name = (drive.value(QStringLiteral("Vendor")).toString() + QLatin1Char(' ') + drive.value(QStringLiteral("Model")).toString()).trimmed();
        if (name.isEmpty())
            name = device;
        const QStringList mounts = mountsOf(it.value());
        QVariantMap m{{QStringLiteral("object"), it.key()}, {QStringLiteral("name"), name}, {QStringLiteral("path"), QString()},
                      {QStringLiteral("total"), block.value(QStringLiteral("Size")).toLongLong()}, {QStringLiteral("free"), -1},
                      {QStringLiteral("device"), device}, {QStringLiteral("encrypted"), crypto},
                      {QStringLiteral("removable"), removable}, {QStringLiteral("system"), block.value(QStringLiteral("HintSystem")).toBool()}};
        if (mounts.isEmpty()) {
            if (!it->contains(kLoop))                  // (a loop device nobody mounted is being set up)
                out.append(m);
        }
        for (const QString &p : mounts) {
            m[QStringLiteral("path")] = p;
            out.append(m);
        }
    }
    return out;
}

static QString failure(const QDBusMessage &r, const QString &otherwise)
{
    if (r.type() == QDBusMessage::ReplyMessage)
        return {};
    const QString n = r.errorName(), text = r.errorMessage();
    if (n.contains(QLatin1String("NotAuthorizedDismissed")) || n.contains(QLatin1String("Cancelled")))
        return QStringLiteral("-");                    // the person closed the password dialog
    if (n.contains(QLatin1String("NotAuthorized")))
        return otherwise + QStringLiteral(": ") + say("permission denied");
    if (n.contains(QLatin1String("DeviceBusy")) || text.contains(QLatin1String("target is busy")))
        return otherwise + QStringLiteral(": ") + say("the drive is in use. Close the files on it and try again.");
    return otherwise + QStringLiteral(": ") + text.section(QLatin1String(": "), -1);
}

QString Volumes::mount(const QString &object, QString *path)
{
    const QDBusMessage r = call(object, kFilesystem, "Mount", {QVariantMap()});
    if (r.type() == QDBusMessage::ReplyMessage) {
        *path = r.arguments().value(0).toString();
        return {};
    }
    if (r.errorName().contains(QLatin1String("AlreadyMounted"))) {
        *path = mountsOf(objects().value(object)).value(0);
        if (!path->isEmpty())
            return {};
    }
    return failure(r, say("Could not mount the drive"));
}

QString Volumes::unlock(const QString &object, const QString &passphrase, QString *path)
{
    const QDBusMessage r = call(object, kEncrypted, "Unlock", {passphrase, QVariantMap()});
    if (r.type() != QDBusMessage::ReplyMessage) {
        const QString e = failure(r, say("Could not unlock the drive"));
        return r.errorMessage().contains(QLatin1String("passphrase"), Qt::CaseInsensitive) || r.errorMessage().contains(QLatin1String("Operation not permitted"))
                   ? say("Incorrect passphrase") : e;
    }
    return mount(pathOf(r.arguments().value(0)), path);
}

QString Volumes::release(const QString &object, bool eject)
{
    const Objects all = objects();
    const QString drive = driveOf(all, object);
    QStringList volumes{object};
    if (eject && drive.size() > 1)
        for (auto it = all.begin(); it != all.end(); ++it)
            if (it.key() != object && it->contains(kFilesystem) && driveOf(all, it.key()) == drive)
                volumes.append(it.key());
    for (const QString &v : std::as_const(volumes)) {
        const Interfaces o = all.value(v);
        for (int i = int(mountsOf(o).size()); i > 0; --i)
            if (const QString e = failure(call(v, kFilesystem, "Unmount", {QVariantMap()}), say("Could not unmount the drive")); !e.isEmpty())
                return e;
        if (const QString b = backing(o); !b.isEmpty())
            if (const QString e = failure(call(b, kEncrypted, "Lock", {QVariantMap()}), say("Could not lock the drive")); !e.isEmpty())
                return e;
    }
    if (!eject || drive.size() <= 1)
        return {};
    const QVariantMap d = all.value(drive).value(kDrive);
    if (d.value(QStringLiteral("CanPowerOff")).toBool())
        return failure(call(drive, kDrive, "PowerOff", {QVariantMap()}), say("Could not eject the drive"));
    if (d.value(QStringLiteral("Ejectable")).toBool())
        return failure(call(drive, kDrive, "Eject", {QVariantMap()}), say("Could not eject the drive"));
    return {};
}

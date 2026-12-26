// The transfer engine alone: copy, move, replace, merge, swap names, full disk, undo and redo.
//   cmake --build build --target transfer_test && build/files/transfer_test [a folder on a tiny, separate drive]
// Uses a private trash (XDG_DATA_HOME) in a temporary folder.
#include "../transfer.h"
#include <QCoreApplication>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QTemporaryDir>
#include <cstdio>
#include <sys/stat.h>

static int failed = 0;
#define CHECK(x) do { if (!(x)) { ++failed; printf("FAILED %s:%d  %s\n", __FILE__, __LINE__, #x); } } while (0)

static void put(const QString &p, const QByteArray &t)
{
    QDir().mkpath(QFileInfo(p).absolutePath());
    QFile f(p);
    if (f.open(QIODevice::WriteOnly)) f.write(t);
}
static QByteArray get(const QString &p) { QFile f(p); return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray("<none>"); }
static QMap<QString, QByteArray> tree(const QString &d)
{
    QMap<QString, QByteArray> m;
    QDirIterator it(d, QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden | QDir::System, QDirIterator::Subdirectories);
    while (it.hasNext()) { it.next(); m.insert(QDir(d).relativeFilePath(it.filePath()), it.fileInfo().isDir() ? "<dir>" : get(it.filePath())); }
    return m;
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QTemporaryDir home(QDir::homePath() + QStringLiteral("/.cache/shade-transfer-test-XXXXXX"));   // (the trash must be on its drive)
    qputenv("XDG_DATA_HOME", QFile::encodeName(home.path() + QStringLiteral("/data")));
    QDir().mkpath(home.path() + QStringLiteral("/data"));
    const QString r = home.path() + QStringLiteral("/w");
    Transfer t;
    auto fresh = [&] { QDir(r).removeRecursively(); QDir().mkpath(r + "/dst"); };
    // there and back and there again
    auto roundTrip = [&](const TransferResult &done, const QMap<QString, QByteArray> &before) {
        const auto after = tree(r);
        const TransferResult u = t.reverse(done.steps);
        CHECK(u.problem.isEmpty());
        CHECK(tree(r) == before);
        const TransferResult re = t.reverse(u.steps);
        CHECK(re.problem.isEmpty());
        CHECK(tree(r) == after);
        const TransferResult u2 = t.reverse(re.steps);
        CHECK(tree(r) == before);
        if (!u.problem.isEmpty()) printf("  %s\n", qPrintable(u.problem));
        if (!re.problem.isEmpty()) printf("  %s\n", qPrintable(re.problem));
    };

    fresh();                                                       // copy: keeps both
    put(r + "/a.txt", "new"); put(r + "/dst/a.txt", "old"); put(r + "/d/x/y.txt", "deep");
    QFile::link("../nowhere", r + "/d/link");
    auto before = tree(r);
    auto res = t.run({r + "/a.txt", r + "/d"}, r + "/dst", false, {});
    CHECK(res.problem.isEmpty()); CHECK(get(r + "/dst/a (2).txt") == "new"); CHECK(get(r + "/dst/a.txt") == "old");
    CHECK(get(r + "/dst/d/x/y.txt") == "deep"); CHECK(QFileInfo(r + "/dst/d/link").readSymLink() == "../nowhere");
    roundTrip(res, before);

    fresh();                                                       // replace, by copy and by move
    put(r + "/a.txt", "new"); put(r + "/dst/a.txt", "old");
    before = tree(r);
    res = t.run({r + "/a.txt"}, r + "/dst", false, {{r + "/a.txt", "replace"}});
    CHECK(res.problem.isEmpty()); CHECK(get(r + "/dst/a.txt") == "new"); CHECK(get(r + "/a.txt") == "new");
    roundTrip(res, before);
    res = t.run({r + "/a.txt"}, r + "/dst", true, {{r + "/a.txt", "replace"}});
    CHECK(get(r + "/dst/a.txt") == "new"); CHECK(!Files::exists(r + "/a.txt"));
    roundTrip(res, before);

    res = t.run({r + "/a.txt"}, r + "/dst", true, {{r + "/a.txt", "skip"}});
    CHECK(res.steps.isEmpty()); CHECK(tree(r) == before);

    for (bool move : {false, true}) {                              // merge
        fresh();
        put(r + "/d/same.txt", "new"); put(r + "/d/only.txt", "1"); put(r + "/d/sub/s.txt", "2"); put(r + "/d/fresh/f.txt", "3");
        put(r + "/dst/d/same.txt", "old"); put(r + "/dst/d/kept.txt", "4"); put(r + "/dst/d/sub/k.txt", "5");
        before = tree(r);
        res = t.run({r + "/d"}, r + "/dst", move, {{r + "/d", "merge"}});
        CHECK(res.problem.isEmpty()); CHECK(get(r + "/dst/d/same.txt") == "new"); CHECK(get(r + "/dst/d/kept.txt") == "4");
        CHECK(get(r + "/dst/d/sub/s.txt") == "2"); CHECK(get(r + "/dst/d/sub/k.txt") == "5"); CHECK(get(r + "/dst/d/fresh/f.txt") == "3");
        CHECK(Files::exists(r + "/d") == !move);
        const auto u = t.reverse(res.steps);
        CHECK(u.problem.isEmpty()); CHECK(tree(r) == before);
    }

    fresh();                                                       // a folder into itself; replacing what holds the source
    put(r + "/d/d/x", "1");
    before = tree(r);
    CHECK(!t.run({r + "/d"}, r + "/d/d", true, {}).problem.isEmpty());
    CHECK(!t.run({r + "/d/d"}, r, true, {{r + "/d/d", "replace"}}).problem.isEmpty());
    CHECK(tree(r) == before);

    fresh();                                                       // names: a swap, a taken one
    put(r + "/a", "A"); put(r + "/b", "B"); put(r + "/c", "C");
    before = tree(r);
    res = t.rename({r + "/a", r + "/b"}, {r + "/b", r + "/a"});
    CHECK(res.problem.isEmpty()); CHECK(get(r + "/a") == "B"); CHECK(get(r + "/b") == "A");
    roundTrip(res, before);
    CHECK(!t.rename({r + "/a"}, {r + "/c"}).problem.isEmpty()); CHECK(tree(r) == before);
    CHECK(!t.rename({r + "/a", r + "/b"}, {r + "/z", r + "/z"}).problem.isEmpty()); CHECK(tree(r) == before);

    fresh();                                                       // permissions
    put(r + "/a", "A"); chmod(QFile::encodeName(r + "/a").constData(), 0600);
    CHECK(t.reverse({{Step::Mode, r + "/a", "644"}}).steps.value(0).to == "600");

    fresh();                                                       // two sources of one name
    put(r + "/1/a.txt", "1"); put(r + "/2/a.txt", "2");
    res = t.run({r + "/1/a.txt", r + "/2/a.txt"}, r + "/dst", false, {});
    CHECK(res.problem.isEmpty()); CHECK(get(r + "/dst/a.txt") == "1"); CHECK(get(r + "/dst/a (2).txt") == "2");

    if (argc > 1) {                                                // another drive, an unreadable file, a full drive
        fresh();
        put(r + "/d/a", "A"); put(r + "/d/b", "B");
        const QString other = QString::fromLocal8Bit(argv[1]);
        put(r + "/m/a", QByteArray(1000, 'a'));
        before = tree(r);
        res = t.run({r + "/m"}, other, true, {});
        CHECK(res.problem.isEmpty()); CHECK(!Files::exists(r + "/m")); CHECK(get(other + "/m/a").size() == 1000);
        CHECK(t.reverse(res.steps).problem.isEmpty()); CHECK(tree(r) == before); CHECK(!Files::exists(other + "/m"));

        chmod(QFile::encodeName(r + "/d/b").constData(), 0);
        res = t.run({r + "/d"}, other, true, {});
        CHECK(!res.problem.isEmpty()); CHECK(Files::exists(r + "/d/a")); CHECK(!Files::exists(other + "/d"));
        chmod(QFile::encodeName(r + "/d/b").constData(), 0644);

        put(r + "/big", QByteArray(8 << 20, 'b'));
        res = t.run({r + "/big"}, other, true, {});
        printf("  full: %s\n", qPrintable(res.problem));
        CHECK(!res.problem.isEmpty()); CHECK(Files::exists(r + "/big")); CHECK(!Files::exists(other + "/big"));
        // full to the last byte, without the check beforehand noticing: small files, no room for their data
        QFile fill(other + "/fill");
        if (fill.open(QIODevice::WriteOnly | QIODevice::Unbuffered)) while (fill.write(QByteArray(4096, 'x')) == 4096) {}
        fill.close();
        put(r + "/small", QByteArray(3000, 's'));
        Transfer raw;
        raw.checkRoom = false;
        res = raw.run({r + "/small"}, other, true, {});
        printf("  full: %s\n", qPrintable(res.problem));
        CHECK(!res.problem.isEmpty()); CHECK(get(r + "/small").size() == 3000); CHECK(!Files::exists(other + "/small"));
        fill.remove();
    }
    printf(failed ? "%d failed\n" : "all passed\n", failed);
    return failed != 0;
}

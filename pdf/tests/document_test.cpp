// The PDF engine without its window: cmake --build build --target pdf_test, then
//   pdflatex pdf/tests/sample.tex (twice) && QT_QPA_PLATFORM=offscreen build/pdf/pdf_test sample.pdf
#include "../pdfdocument.h"

#include <QEventLoop>
#include <QFile>
#include <QGuiApplication>
#include <QTemporaryDir>
#include <QTimer>
#include <cstdio>

static int s_bad = 0;
#define CHECK(x) do { if (!(x)) { ++s_bad; std::printf("FAILED %d: %s\n", __LINE__, #x); } } while (0)

static void wait(QObject *o, const char *signal, int ms = 60000)
{
    QEventLoop loop;
    QObject::connect(o, signal, &loop, SLOT(quit()));
    QTimer::singleShot(ms, &loop, &QEventLoop::quit);
    loop.exec();
}
static QStringList texts(PdfDocument &d)
{
    QStringList l;
    for (int i = 0; i < d.pageCount(); ++i)
        l.append(d.pageText(i).simplified().left(24));
    return l;
}
static QVariantList hits(PdfDocument &d, const QString &t, bool c, bool w)
{
    d.search(t, c, w);
    while (d.searching())
        wait(&d, SIGNAL(hitsChanged()), 5000);
    return d.hits();
}

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    QTemporaryDir dir;
    const QString f = dir.filePath("a.pdf");
    QFile::copy(QString::fromLocal8Bit(argv[1]), f);
    PdfDocument d;
    CHECK(d.open(f));
    const QStringList first = texts(d);
    const int n = d.pageCount();
    CHECK(n == 5);
    CHECK(d.pageLabel(1) == "ii" && d.pageLabel(2) == "1" && d.pageOfLabel("ii") == 1);
    CHECK(d.properties()["author"] == "Shade" && d.outline().size() == 3 && !d.dirty());

    // search
    CHECK(hits(d, "fox", false, false).size() == 3);
    CHECK(hits(d, "fox", false, true).size() == 2);
    CHECK(hits(d, "Fox", true, false).size() == 1);
    CHECK(hits(d, "Fox", true, false).first().toMap()["text"].toString().contains("lazy dog"));

    // selecting
    const QVariantMap hit = hits(d, "brown", false, false).first().toMap();
    const double x = hit["x"].toDouble() + 6, y = hit["y"].toDouble() + 5;
    CHECK(d.spanText(d.span(2, x, y, 2, x, y, 1)) == "brown");
    const QString paragraph = d.spanText(d.span(2, x, y, 2, x, y, 2)).simplified();
    CHECK(paragraph.startsWith("The quick") && paragraph.endsWith("foxes too."));
    const QVariantMap wide = d.span(2, x, y, 4, 300, 300, 0);
    CHECK(wide["pages"].toList().size() == 3);
    CHECK(d.spanText(wide).contains("beta page") && !d.spanText(wide).contains("quick"));

    // annotations, over pages, and back
    CHECK(d.addMarkup("highlight", wide, Qt::yellow) && d.annotations().size() == 3 && d.dirty());
    CHECK(d.undo() && d.annotations().isEmpty() && !d.dirty());
    CHECK(d.redo() && d.annotations().size() == 3);
    CHECK(d.addMarkup("underline", d.span(2, x, y, 2, x, y, 1), Qt::red));
    CHECK(d.addShape(0, "ink", {QPointF(100, 500), QPointF(150, 550), QPointF(200, 500)}, Qt::blue, 2));
    CHECK(d.addShape(0, "arrow", {QPointF(100, 600), QPointF(200, 620)}, Qt::blue, 2));
    CHECK(d.addShape(0, "rectangle", {QPointF(300, 600), QPointF(400, 650)}, Qt::blue, 2));
    CHECK(d.addShape(0, "ellipse", {QPointF(300, 500), QPointF(400, 550)}, Qt::blue, 2));
    CHECK(d.addText(0, 100, 400, 200, 40, "Text box", Qt::red, 14));
    CHECK(d.annotationAt(0, 125, 525, 4)["type"] == "ink" && d.annotationAt(0, 150, 510, 4).isEmpty());
    CHECK(d.annotationAt(0, 150, 610, 4)["type"] == "line" && d.annotationAt(0, 350, 625, 4).isEmpty());
    const QVariantMap ink = d.annotationAt(0, 125, 525, 4);
    CHECK(d.moveAnnotation(0, ink["index"].toInt(), 0, 100) && d.annotationAt(0, 125, 625, 4)["type"] == "ink");
    CHECK(d.annotationsText().contains("## Page i") && d.annotationsText().contains("**Underline:** “brown”"));

    // a form
    CHECK(d.hasForm());
    QVariantList fs = d.fields(4);
    CHECK(fs.size() == 5);
    for (const QVariant &v : fs) {
        const QVariantMap m = v.toMap();
        const int i = m["index"].toInt();
        if (m["type"] == "text") CHECK(d.setField(4, i, "Jo Doe") && d.fields(4)[i].toMap()["value"] == "Jo Doe");
        else if (m["type"] == "check") CHECK(d.setField(4, i, true) && d.fields(4)[i].toMap()["value"].toBool());
        else if (m["type"] == "combo") CHECK(m["options"].toStringList().size() == 3 && d.setField(4, i, "Green") && !d.fields(4)[i].toMap()["value"].toString().isEmpty());
        else CHECK(m["type"] == "radio" && d.setField(4, i, true) && d.fields(4)[i].toMap()["value"].toBool());
    }
    int radios = 0;
    for (const QVariant &v : d.fields(4)) radios += v.toMap()["type"] == "radio" && v.toMap()["value"].toBool();
    CHECK(radios == 1);
    CHECK(d.save() && !d.dirty() && d.annotations().size() == 9 && d.fields(4).first().toMap()["value"] == "Jo Doe");

    // whole pages: each undone and redone
    CHECK(d.movePages({4}, 0) && texts(d) == QStringList({first[4], first[0], first[1], first[2], first[3]}) );
    CHECK(d.outline().last().toMap()["page"] == 0);
    CHECK(d.undo() && texts(d) == first && d.pageCount() == n && !d.dirty());
    CHECK(d.redo() && d.pageText(0).simplified().left(24) == first[4]);
    CHECK(d.undo());
    CHECK(d.movePages({0, 1}, 5) && texts(d) == QStringList({first[2], first[3], first[4], first[0], first[1]}) && d.undo());
    CHECK(d.deletePages({0, 1}) && d.pageCount() == 3 && d.pageText(0).simplified().left(24) == first[2]);
    CHECK(d.annotations().size() == 4);
    CHECK(d.undo() && texts(d) == first && d.annotations().size() == 9);
    const double w = d.pageWidth(0), h = d.pageHeight(0);
    CHECK(d.turnPages({0}, 90) && qAbs(d.pageWidth(0) - h) < 1 && qAbs(d.pageHeight(0) - w) < 1 && d.undo() && qAbs(d.pageWidth(0) - w) < 1);
    CHECK(d.insertBlank(1) && d.pageCount() == 6 && d.pageText(1).isEmpty());
    CHECK(d.insertFile(6, f) && d.pageCount() == 11 && d.pageText(6).simplified().left(24) == first[0]);
    const QImage scan = d.render(2 + 1, 150 / 72.0);
    const QString png = dir.filePath("scan.png"), out = dir.filePath("out.pdf");
    CHECK(scan.save(png) && d.insertFile(0, png) && d.pageCount() == 12 && d.pageText(0).isEmpty());
    CHECK(d.extractPages({0, 3}, out));
    CHECK(d.pageCount() == 12 && d.dirty());
    CHECK(d.setProperties({{"title", "New title"}}) && d.title() == "New title");
    CHECK(d.save() && d.pageCount() == 12 && d.title() == "New title" && !d.dirty() && d.annotations().size() == 9);
    PdfDocument e;
    CHECK(e.open(out) && e.pageCount() == 2);

    // recognizing the scan, turned as a scanner would leave it
    e.turnPages({0}, 90);
    e.turnPages({0}, -90);
    if (!e.recognitionLanguages().isEmpty()) {
        e.recognize("eng");
        wait(&e, SIGNAL(recognitionDone(int,QString)));
        CHECK(e.pageText(0).contains("quick brown fox"));
        const QVariantMap r = hits(e, "quick", false, false).value(0).toMap(), was = hits(d, "quick", false, false).value(0).toMap();
        const double k = e.pageWidth(0) / d.pageWidth(3);
        std::printf("recognized at %.1f %.1f, printed at %.1f %.1f\n", r["x"].toDouble() / k, r["y"].toDouble() / k, was["x"].toDouble(), was["y"].toDouble());
        CHECK(qAbs(r["x"].toDouble() / k - was["x"].toDouble()) < 8 && qAbs(r["y"].toDouble() / k - was["y"].toDouble()) < 8);
        CHECK(e.undo() && e.pageText(0).isEmpty() && e.redo() && e.save() && e.pageText(0).contains("lazy dog"));
    }
    // a password
    if (argc > 2) {
        const QString g = dir.filePath("locked.pdf");
        QFile::copy(QString::fromLocal8Bit(argv[2]), g);
        PdfDocument s;
        CHECK(!s.open(g) && s.locked() && s.pageCount() == 0);
        CHECK(!s.unlock("no") && s.wrongPassword());
        CHECK(s.unlock("secret") && s.pageCount() == n && s.encrypted());
        CHECK(s.addNote(0, 50, 50, "hello", Qt::red) && s.save() && s.annotations().size() == 1);
        CHECK(s.deletePages({0}) && s.save() && s.pageCount() == n - 1);
        PdfDocument t;
        CHECK(!t.open(g) && t.locked() && t.unlock("secret"));      // still protected
    }
    std::printf(s_bad ? "%d failed\n" : "all passed\n", s_bad);
    return s_bad != 0;
}

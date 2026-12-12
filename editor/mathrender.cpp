#include "mathrender.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QPainter>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <memory>

// ---------------------------------------------------------------------------- spans

namespace Math {

QList<Span> find(const QString &t, const QList<bool> &blocked)
{
    auto free = [&](int from, int to) {          // no blocked character in [from, to)
        if (blocked.isEmpty())
            return true;
        for (int k = from; k < to; ++k)
            if (blocked.value(k))
                return false;
        return true;
    };
    auto dollar = [&](int k) { return k < t.size() && t[k] == QLatin1Char('$'); };

    QList<Span> out;
    const int n = t.size();
    for (int i = 0; i < n; ++i) {
        const QChar c = t[i];
        if (c == QLatin1Char('\\')) { ++i; continue; }
        if (c != QLatin1Char('$'))
            continue;
        if (dollar(i + 1)) {                                   // $$ display $$
            int j = i + 2;
            for (; j + 1 < n; ++j) {
                if (t[j] == QLatin1Char('\\')) { ++j; continue; }
                if (dollar(j) && dollar(j + 1)) break;
            }
            if (j + 1 < n) {
                const QString tex = t.mid(i + 2, j - i - 2).trimmed();
                if (!tex.isEmpty() && free(i, j + 2)) {
                    out.append({i, j + 2 - i, tex, true});
                    i = j + 1;
                    continue;
                }
            }
            ++i;                                               // a lone $$: skip both
            continue;
        }
        if (i + 1 >= n || t[i + 1].isSpace())
            continue;
        int j = i + 1;                                         // $ inline $, one line
        for (; j < n && t[j] != QLatin1Char('\n'); ++j) {
            if (t[j] == QLatin1Char('\\')) { ++j; continue; }
            if (t[j] == QLatin1Char('$')
                && !t[j - 1].isSpace()
                && !(j + 1 < n && t[j + 1].isDigit()))
                break;
        }
        if (j < n && t[j] == QLatin1Char('$') && j > i + 1 && free(i, j + 1)) {
            out.append({i, j + 1 - i, t.mid(i + 1, j - i - 1), false});
            i = j;
        }
    }
    return out;
}

QString source(const QString &tex, bool display)
{
    return display ? QStringLiteral("$$") + tex + QStringLiteral("$$") : QLatin1Char('$') + tex + QLatin1Char('$');
}

} // namespace Math

// ---------------------------------------------------------------------------- renderer

MathRenderer::MathRenderer(QObject *parent) : QObject(parent) {}

QString MathRenderer::cacheDir() const
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
                        + QStringLiteral("/shade-apps/math");
    QDir().mkpath(dir);
    return dir;
}

QString MathRenderer::key(const QString &tex, bool display, const Style &s)
{
    // v2: bold math (the body text is SemiBold; hairline Computer Modern read too light)
    const QString id = QStringLiteral("v2") + tex + QChar(0) + (display ? u"d" : u"i") + s.color.name() + QString::number(s.px)
                       + u'/' + QString::number(s.descent);
    return QString::fromLatin1(QCryptographicHash::hash(id.toUtf8(), QCryptographicHash::Sha1).toHex());
}

QImage MathRenderer::get(const QString &tex, bool display, const Style &style, bool *failed)
{
    const QString k = key(tex, display, style);
    if (failed)
        *failed = m_failed.contains(k);
    if (auto it = m_images.constFind(k); it != m_images.constEnd())
        return *it;
    if (m_failed.contains(k))
        return {};
    QImage disk(cacheDir() + u'/' + k + QStringLiteral(".png"));
    if (!disk.isNull()) {
        disk.setDevicePixelRatio(Scale);
        m_images.insert(k, disk);
        return disk;
    }
    if (!m_queued.contains(k)) {
        m_queued.insert(k);
        m_queue.append({k, tex, display, style});
        pump();
    }
    return {};
}

void MathRenderer::pump()
{
    while (m_running < 2 && !m_queue.isEmpty()) {
        ++m_running;
        run(m_queue.takeFirst());
    }
}

void MathRenderer::run(const Job &job)
{
    auto dir = std::make_shared<QTemporaryDir>();
    const QString path = dir->path();
    const QColor c = job.style.color.isValid() ? job.style.color : QColor(Qt::white);
    QFile tex(path + QStringLiteral("/m.tex"));
    if (!dir->isValid() || !tex.open(QIODevice::WriteOnly)) {
        finish(job, {});
        return;
    }
    // preview's tightpage lets dvipng report the baseline (--depth) exactly
    tex.write(QStringLiteral("\\documentclass{article}\n"
                             "\\usepackage{amsmath,amssymb,amsfonts,mathtools,xcolor}\n"
                             "\\usepackage[active,tightpage]{preview}\n"
                             "\\begin{document}\\begin{preview}\\boldmath\\color[HTML]{%1}$%2%3$\\end{preview}\\end{document}\n")
                  .arg(c.name().mid(1).toUpper(), job.display ? QStringLiteral("\\displaystyle ") : QString(), job.tex)
                  .toUtf8());
    tex.close();

    auto *latex = new QProcess(this);
    latex->setWorkingDirectory(path);
    connect(latex, &QProcess::finished, this, [this, job, dir, path, latex](int code, QProcess::ExitStatus st) {
        latex->deleteLater();
        if (st != QProcess::NormalExit || code != 0) {
            finish(job, {});
            return;
        }
        // TeX's 10 pt set a little larger than the body font, at 2× for a crisp downscale
        const int dpi = qRound(job.style.px * 1.12 * 72.27 / 10.0 * Scale);
        auto *png = new QProcess(this);
        png->setWorkingDirectory(path);
        connect(png, &QProcess::finished, this, [this, job, dir, path, png](int code, QProcess::ExitStatus st) {
            png->deleteLater();
            QImage img(path + QStringLiteral("/m.png"));
            if (st != QProcess::NormalExit || code != 0 || img.isNull()) {
                finish(job, {});
                return;
            }
            const auto m = QRegularExpression(QStringLiteral("depth=(-?\\d+)"))
                               .match(QString::fromLatin1(png->readAllStandardOutput()));
            const int depth = m.hasMatch() ? qMax(0, m.captured(1).toInt()) : 0;
            // Qt lays an AlignBaseline object with the font's descent below the baseline, and an
            // AlignMiddle one centred on it: pad so the formula's own baseline lands there
            const int h = img.height(), desc = job.style.descent * Scale;
            int top = 0, bottom = 0;
            QString align = QStringLiteral("baseline");
            if (depth <= desc) {
                bottom = desc - depth;
            } else {
                align = QStringLiteral("middle");
                const int above = h - depth;
                if (above > depth) bottom = above - depth; else top = depth - above;
            }
            QImage out(img.width(), h + top + bottom, QImage::Format_ARGB32_Premultiplied);
            out.fill(Qt::transparent);
            QPainter(&out).drawImage(0, top, img);
            out.setText(QStringLiteral("align"), align);
            out.save(cacheDir() + u'/' + job.key + QStringLiteral(".png"));
            finish(job, out);
        });
        png->start(QStringLiteral("dvipng"), {QStringLiteral("-q"), QStringLiteral("-T"), QStringLiteral("tight"),
                                              QStringLiteral("-D"), QString::number(dpi),
                                              QStringLiteral("-bg"), QStringLiteral("Transparent"),
                                              QStringLiteral("--gamma"), QStringLiteral("1.6"),   // fuller strokes
                                              QStringLiteral("--depth"), QStringLiteral("-o"),
                                              QStringLiteral("m.png"), QStringLiteral("m.dvi")});
    });
    latex->start(QStringLiteral("latex"), {QStringLiteral("-interaction=nonstopmode"), QStringLiteral("-halt-on-error"),
                                           QStringLiteral("-no-shell-escape"), QStringLiteral("m.tex")});
}

void MathRenderer::finish(const Job &job, const QImage &image)
{
    --m_running;
    m_queued.remove(job.key);
    if (image.isNull()) {
        m_failed.insert(job.key);
    } else {
        QImage img = image;
        img.setDevicePixelRatio(Scale);
        m_images.insert(job.key, img);
    }
    emit ready();
    pump();
}

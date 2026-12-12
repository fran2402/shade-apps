#include "hypr.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJSEngine>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>

static const QStringList kRepeating = {
    QStringLiteral("monitor"), QStringLiteral("gesture"), QStringLiteral("windowrule"), QStringLiteral("windowrulev2"),
    QStringLiteral("animation"), QStringLiteral("env"), QStringLiteral("workspace"), QStringLiteral("bezier")};

static QString luaCall(const QString &key, const QString &value);

Hypr::Hypr(QObject *parent) : QObject(parent) { load(); }

bool Hypr::running() const { return !qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE").isEmpty(); }

QString Hypr::confPath() const
{
    return QDir::homePath() + QStringLiteral("/.config/hypr/shade-settings.conf");
}

QString Hypr::luaPath() const
{
    return QDir::homePath() + QStringLiteral("/.config/hypr/shade-settings.lua");
}

// Hyprland reads hyprland.lua instead of hyprland.conf when there is one
bool Hypr::lua() const
{
    return QFileInfo::exists(QDir::homePath() + QStringLiteral("/.config/hypr/hyprland.lua"));
}

QString Hypr::mainConf() const
{
    return QDir::homePath() + (lua() ? QStringLiteral("/.config/hypr/hyprland.lua") : QStringLiteral("/.config/hypr/hyprland.conf"));
}

static QString readAll(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
}

bool Hypr::sourced() const
{
    const QString main = readAll(mainConf());
    if (lua())
        return main.contains(QLatin1String("shade-settings.lua"));
    // hyprland.conf, and one level of the files it sources
    if (main.contains(QLatin1String("shade-settings.conf")))
        return true;
    static const QRegularExpression src(QStringLiteral("^\\s*source\\s*=\\s*(.+)$"), QRegularExpression::MultilineOption);
    auto it = src.globalMatch(main);
    while (it.hasNext()) {
        QString p = it.next().captured(1).trimmed();
        if (p.startsWith(QLatin1Char('~')))
            p = QDir::homePath() + p.mid(1);
        if (readAll(p).contains(QLatin1String("shade-settings.conf")))
            return true;
    }
    return false;
}

bool Hypr::addSource()
{
    if (sourced())
        return true;
    QFile f(mainConf());
    if (!f.open(QIODevice::Append))
        return false;
    if (lua())
        f.write("\n-- settings from the shade Settings app; keep this last so its values win\n"
                "pcall(dofile, os.getenv(\"HOME\") .. \"/.config/hypr/shade-settings.lua\")\n");
    else
        f.write("\n# settings from the shade Settings app; keep this last so its values win\n"
                "source = ~/.config/hypr/shade-settings.conf\n");
    f.close();
    emit sourcedChanged();
    return true;
}

void Hypr::load()
{
    m_lines.clear();
    const QString text = readAll(confPath());
    for (const QString &raw : text.split(QLatin1Char('\n'))) {
        const QString t = raw.trimmed();
        const int eq = t.indexOf(QLatin1Char('='));
        if (t.isEmpty() || t.startsWith(QLatin1Char('#')) || eq < 0) {
            if (!t.isEmpty())
                m_lines << Line{QString(), QString(), raw};
            continue;
        }
        m_lines << Line{t.left(eq).trimmed(), t.mid(eq + 1).trimmed(), raw};
    }
}

void Hypr::save()
{
    QString out = QStringLiteral("# shade-settings.conf: written by the shade Settings app (sourced from hyprland.conf).\n"
                                 "# Edit it if you like: the app keeps lines it doesn't manage.\n\n");
    QStringList body;
    for (const Line &l : m_lines) {
        if (l.key.isEmpty()) {
            if (!l.raw.trimmed().startsWith(QLatin1String("# shade-settings.conf")) && !l.raw.trimmed().startsWith(QLatin1String("# Edit it if you like")))
                body << l.raw;
        } else {
            body << l.key + QStringLiteral(" = ") + l.value;
        }
    }
    out += body.join(QLatin1Char('\n')) + QLatin1Char('\n');
    QDir().mkpath(QFileInfo(confPath()).absolutePath());
    QSaveFile f(confPath());
    if (f.open(QIODevice::WriteOnly)) {
        f.write(out.toUtf8());
        f.commit();
    }
    if (lua()) {
        // the same lines for hyprland.lua; one bad line mustn't stop the rest (or the config)
        QString code = QStringLiteral(
            "-- shade-settings.lua: written by the shade Settings app from shade-settings.conf (edit that one:\n"
            "-- this file is rewritten on every change). hyprland.lua loads it last.\n\n"
            "local function try(f)\n"
            "    local ok, err = pcall(f)\n"
            "    if not ok then print(\"shade-settings.lua: \" .. tostring(err)) end\n"
            "end\n\n");
        // curves first: an animation can only name a curve that exists
        for (const bool curves : {true, false})
            for (const Line &l : m_lines) {
                if ((l.key == QLatin1String("bezier")) != curves)
                    continue;
                const QString call = luaCall(l.key, l.value);
                if (!call.isEmpty())
                    code += QStringLiteral("try(function() ") + call + QStringLiteral(" end)\n");
            }
        QSaveFile lf(luaPath());
        if (lf.open(QIODevice::WriteOnly)) {
            lf.write(code.toUtf8());
            lf.commit();
        }
    }
    emit changed();
}

// ── Lua (hyprland.lua): a shade-settings.conf line as the hl.* call that does the same
static QString luaStr(const QString &s)
{
    QString e = s;
    e.replace(QLatin1Char('\\'), QLatin1String("\\\\")).replace(QLatin1Char('"'), QLatin1String("\\\"")).replace(QLatin1Char('\n'), QLatin1String("\\n"));
    return QLatin1Char('"') + e + QLatin1Char('"');
}

// true / false / numbers as they are, anything else as a string
static QString luaVal(const QString &s)
{
    static const QRegularExpression num(QStringLiteral("^-?(\\d+\\.?\\d*|\\.\\d+)$"));
    const QString t = s.trimmed();
    if (t == QLatin1String("true") || t == QLatin1String("false") || num.match(t).hasMatch())
        return t;
    return luaStr(t);
}

static QStringList fields(const QString &value)
{
    QStringList out;
    for (const QString &f : value.split(QLatin1Char(',')))
        out << f.trimmed();
    return out;
}

static QString luaCall(const QString &key, const QString &value)
{
    if (key.isEmpty())
        return QString();
    // "input:touchpad:tap-to-click = true" -> hl.config({ ["input.touchpad.tap_to_click"] = true })
    if (key.contains(QLatin1Char(':'))) {
        QString k = key;
        k.replace(QLatin1Char(':'), QLatin1Char('.')).replace(QLatin1Char('-'), QLatin1Char('_'));
        return QStringLiteral("hl.config({ [%1] = %2 })").arg(luaStr(k), luaVal(value));
    }
    const QStringList f = fields(value);
    // leaf, on, speed, curve[, style]
    if (key == QLatin1String("animation")) {
        QStringList spec{QStringLiteral("leaf = ") + luaStr(f.value(0)),
                         QStringLiteral("enabled = ") + (f.value(1) == QLatin1String("0") ? QStringLiteral("false") : QStringLiteral("true"))};
        if (f.size() > 2) spec << QStringLiteral("speed = ") + luaVal(f[2]);
        if (f.size() > 3) spec << QStringLiteral("bezier = ") + luaStr(f[3]);
        if (f.size() > 4) spec << QStringLiteral("style = ") + luaStr(f.mid(4).join(QStringLiteral(", ")));
        return QStringLiteral("hl.animation({ ") + spec.join(QStringLiteral(", ")) + QStringLiteral(" })");
    }
    // name, x1, y1, x2, y2 -> hl.curve(name, { type = "bezier", points = { {x1, y1}, {x2, y2} } })
    if (key == QLatin1String("bezier")) {
        if (f.size() < 5)
            return QString();
        return QStringLiteral("hl.curve(%1, { type = \"bezier\", points = { { %2, %3 }, { %4, %5 } } })")
            .arg(luaStr(f[0]), luaVal(f[1]), luaVal(f[2]), luaVal(f[3]), luaVal(f[4]));
    }
    // name, mode, position, scale[, option, value]...
    if (key == QLatin1String("monitor")) {
        QStringList spec{QStringLiteral("output = ") + luaStr(f.value(0))};
        if (f.value(1) == QLatin1String("disable")) {
            spec << QStringLiteral("disabled = true");
        } else {
            if (f.size() > 1) spec << QStringLiteral("mode = ") + luaStr(f[1]);
            if (f.size() > 2) spec << QStringLiteral("position = ") + luaStr(f[2]);
            if (f.size() > 3) spec << QStringLiteral("scale = ") + luaVal(f[3]);
            for (int i = 4; i + 1 < f.size(); i += 2)
                spec << f[i] + QStringLiteral(" = ") + luaVal(f[i + 1]);
        }
        return QStringLiteral("hl.monitor({ ") + spec.join(QStringLiteral(", ")) + QStringLiteral(" })");
    }
    if (key == QLatin1String("env"))
        return QStringLiteral("hl.env(%1, %2)").arg(luaStr(f.value(0)), luaStr(f.mid(1).join(QLatin1Char(','))));
    // fingers, direction, action
    if (key == QLatin1String("gesture"))
        return QStringLiteral("hl.gesture({ fingers = %1, direction = %2, action = %3 })")
            .arg(luaVal(f.value(0)), luaStr(f.value(1)), luaStr(f.mid(2).join(QStringLiteral(", "))));
    // "workspace 4, class:^(x)$": prop:value goes in match, "effect [args]" is a field (no args: true)
    if (key == QLatin1String("windowrule") || key == QLatin1String("windowrulev2")) {
        static const QRegularExpression prop(QStringLiteral("^(\\w+):(.*)$"));
        QStringList match, effects;
        for (const QString &part : f) {
            const auto m = prop.match(part);
            if (m.hasMatch()) {
                match << m.captured(1) + QStringLiteral(" = ") + luaStr(m.captured(2));
            } else if (!part.isEmpty()) {
                const int sp = part.indexOf(QLatin1Char(' '));
                effects << (sp < 0 ? part + QStringLiteral(" = true")
                                   : part.left(sp) + QStringLiteral(" = ") + luaVal(part.mid(sp + 1)));
            }
        }
        return QStringLiteral("hl.window_rule({ match = { ") + match.join(QStringLiteral(", ")) + QStringLiteral(" }, ")
               + effects.join(QStringLiteral(", ")) + QStringLiteral(" })");
    }
    return QString();   // not one the app writes: left to shade-settings.conf
}

void Hypr::apply(const QList<Line> &lines)
{
    if (QStandardPaths::findExecutable(QStringLiteral("hyprctl")).isEmpty() || !running())
        return;
    // one after another, in order: a curve is set before the animation that names it
    m_pending += lines;
    if (!m_applying)
        applyNext();
}

void Hypr::applyNext()
{
    if (m_pending.isEmpty()) {
        m_applying = false;
        return;
    }
    m_applying = true;
    const Line l = m_pending.takeFirst();
    QStringList args;
    if (lua()) {
        const QString call = luaCall(l.key, l.value);
        if (call.isEmpty()) {
            applyNext();
            return;
        }
        args = {QStringLiteral("eval"), call};
    } else {
        args = {QStringLiteral("keyword"), l.key, l.value};
    }
    auto *p = new QProcess(this);
    connect(p, &QProcess::finished, this, [this, p, l](int, QProcess::ExitStatus) {
        // hyprctl prints "ok", or the reason it refused (and exits 0 either way)
        const QString out = QString::fromUtf8(p->readAllStandardOutput()).trimmed();
        if (out != QLatin1String("ok") && !out.isEmpty())
            emit failed(l.key + QStringLiteral(": ") + out.section(QLatin1Char('\n'), 0, 0));
        p->deleteLater();
        applyNext();
    });
    p->start(QStringLiteral("hyprctl"), args);
}

void Hypr::hyprctl(const QStringList &args, const QJSValue &cb)
{
    if (QStandardPaths::findExecutable(QStringLiteral("hyprctl")).isEmpty() || !running()) {
        if (cb.isCallable())
            QJSValue(cb).call({QJSValue()});
        return;
    }
    auto *p = new QProcess(this);
    connect(p, &QProcess::finished, this, [p, cb](int, QProcess::ExitStatus) {
        const QByteArray out = p->readAllStandardOutput();
        if (cb.isCallable())
            QJSValue(cb).call({QString::fromUtf8(out)});
        p->deleteLater();
    });
    p->start(QStringLiteral("hyprctl"), args);
}

static QString text(const QVariant &value)
{
    if (value.metaType() == QMetaType::fromType<bool>())
        return value.toBool() ? QStringLiteral("true") : QStringLiteral("false");
    if (value.metaType() == QMetaType::fromType<double>()) {
        const double d = value.toDouble();
        return d == qint64(d) ? QString::number(qint64(d)) : QString::number(d, 'g', 6);
    }
    return value.toString();
}

void Hypr::get(const QString &option, const QJSValue &cb)
{
    if (QStandardPaths::findExecutable(QStringLiteral("hyprctl")).isEmpty() || !running()) {
        if (cb.isCallable())
            QJSValue(cb).call({QJSValue()});
        return;
    }
    auto *p = new QProcess(this);
    connect(p, &QProcess::finished, this, [this, p, cb](int, QProcess::ExitStatus) {
        const QJsonObject o = QJsonDocument::fromJson(p->readAllStandardOutput()).object();
        QJSValue v;
        QJSEngine *eng = qjsEngine(this);
        if (o.contains(QStringLiteral("int"))) v = QJSValue(o.value(QStringLiteral("int")).toDouble());
        else if (o.contains(QStringLiteral("float"))) v = QJSValue(o.value(QStringLiteral("float")).toDouble());
        else if (o.contains(QStringLiteral("str"))) v = QJSValue(o.value(QStringLiteral("str")).toString());
        else if (o.contains(QStringLiteral("custom"))) v = QJSValue(o.value(QStringLiteral("custom")).toString());
        else if (o.contains(QStringLiteral("vec2")) && eng) v = eng->toScriptValue(o.value(QStringLiteral("vec2")).toVariant());
        if (cb.isCallable())
            QJSValue(cb).call({v});
        p->deleteLater();
    });
    p->start(QStringLiteral("hyprctl"), {QStringLiteral("-j"), QStringLiteral("getoption"), option});
}

QVariant Hypr::saved(const QString &option, const QVariant &fallback) const
{
    for (const Line &l : m_lines)
        if (l.key == option)
            return l.value;
    return fallback;
}

void Hypr::set(const QString &option, const QVariant &value)
{
    const QString v = text(value.metaType() == QMetaType::fromType<QJSValue>() ? value.value<QJSValue>().toVariant() : value);
    // "" = back to the default: Lua refuses empty values for most options, so drop the line and let
    // Hyprland read its config again (once it loads shade-settings.lua)
    if (lua() && v.isEmpty()) {
        unset(option);
        if (sourced())
            reload();
        return;
    }
    bool found = false;
    for (Line &l : m_lines)
        if (l.key == option) { l.value = v; found = true; }
    if (!found)
        m_lines << Line{option, v, QString()};
    save();
    apply({Line{option, v, QString()}});
}

void Hypr::unset(const QString &option)
{
    m_lines.erase(std::remove_if(m_lines.begin(), m_lines.end(), [&](const Line &l) { return l.key == option; }), m_lines.end());
    save();
}

QStringList Hypr::lines(const QString &keyword) const
{
    QStringList out;
    for (const Line &l : m_lines)
        if (l.key == keyword)
            out << l.value;
    return out;
}

void Hypr::setLines(const QString &keyword, const QStringList &values)
{
    // keep the group where it was in the file
    int at = -1;
    for (int i = 0; i < m_lines.size(); ++i)
        if (m_lines[i].key == keyword) { at = i; break; }
    m_lines.erase(std::remove_if(m_lines.begin(), m_lines.end(), [&](const Line &l) { return l.key == keyword; }), m_lines.end());
    if (at < 0 || at > m_lines.size())
        at = m_lines.size();
    for (const QString &v : values)
        m_lines.insert(at++, Line{keyword, v, QString()});
    save();
    // monitors and the like take effect at once by keyword; anything that also needs to go away
    // (a removed rule, gesture) needs the config read again, which works once the file is sourced
    if (keyword == QLatin1String("monitor") || keyword == QLatin1String("animation") || keyword == QLatin1String("bezier") || !sourced()) {
        QList<Line> live;
        for (const QString &v : values)
            live << Line{keyword, v, QString()};
        apply(live);
    } else {
        reload();
    }
}

void Hypr::replaceLine(const QString &keyword, const QString &startsWith, const QString &value)
{
    QStringList vals = lines(keyword);
    bool found = false;
    for (QString &v : vals)
        if (v.startsWith(startsWith)) { v = value; found = true; }
    if (!found)
        vals << value;
    setLines(keyword, vals);
}

void Hypr::json(const QString &what, const QJSValue &cb)
{
    if (QStandardPaths::findExecutable(QStringLiteral("hyprctl")).isEmpty() || !running()) {
        if (cb.isCallable())
            QJSValue(cb).call({QJSValue()});
        return;
    }
    auto *p = new QProcess(this);
    connect(p, &QProcess::finished, this, [this, p, cb](int, QProcess::ExitStatus) {
        QJSEngine *eng = qjsEngine(this);
        const QVariant v = QJsonDocument::fromJson(p->readAllStandardOutput()).toVariant();
        if (cb.isCallable())
            QJSValue(cb).call({eng ? eng->toScriptValue(v) : QJSValue()});
        p->deleteLater();
    });
    QStringList args = what.split(QLatin1Char(' '));
    args.prepend(QStringLiteral("-j"));
    p->start(QStringLiteral("hyprctl"), args);
}

void Hypr::dispatch(const QString &args)
{
    hyprctl(QStringList{QStringLiteral("dispatch")} + args.split(QLatin1Char(' ')));
}

void Hypr::reload()
{
    hyprctl({QStringLiteral("reload")});
}

#include "pdfdocument.h"

// PdfDocument: form fields.

static pdf_annot *nthField(fz_context *ctx, pdf_page *pp, int index)
{
    pdf_annot *w = pp ? pdf_first_widget(ctx, pp) : nullptr;
    for (int i = 0; w && i < index; ++i)
        w = pdf_next_widget(ctx, w);
    return w;
}

bool PdfDocument::hasForm() const
{
    for (const QVariantList &p : m_fields)
        if (!p.isEmpty())
            return true;
    return false;
}

QVariantList PdfDocument::fields(int page) const
{
    return page >= 0 && page < m_fields.size() ? m_fields[page] : QVariantList();
}

void PdfDocument::readFields(int page)
{
    // caller holds m_lock
    QVariantList list;
    fz_page *p = nullptr;
    fz_var(p);
    fz_try(m_ctx)
    {
        p = fz_load_page(m_ctx, m_doc, page);
        int index = 0;
        for (pdf_annot *w = pdf_first_widget(m_ctx, pdf_page_from_fz_page(m_ctx, p)); w; w = pdf_next_widget(m_ctx, w), ++index) {
            const int flags = pdf_annot_field_flags(m_ctx, w);
            QString type;
            QVariant value = QString::fromUtf8(pdf_annot_field_value(m_ctx, w));
            QStringList options, chosen;
            switch (pdf_widget_type(m_ctx, w)) {
            case PDF_WIDGET_TYPE_TEXT: type = QStringLiteral("text"); break;
            case PDF_WIDGET_TYPE_CHECKBOX:
            case PDF_WIDGET_TYPE_RADIOBUTTON: {
                type = pdf_widget_type(m_ctx, w) == PDF_WIDGET_TYPE_CHECKBOX ? QStringLiteral("check") : QStringLiteral("radio");
                pdf_obj *as = pdf_dict_get(m_ctx, pdf_annot_obj(m_ctx, w), PDF_NAME(AS));
                value = as && !pdf_name_eq(m_ctx, as, PDF_NAME(Off));
                break;
            }
            case PDF_WIDGET_TYPE_COMBOBOX:
            case PDF_WIDGET_TYPE_LISTBOX: {
                type = pdf_widget_type(m_ctx, w) == PDF_WIDGET_TYPE_COMBOBOX ? QStringLiteral("combo") : QStringLiteral("list");
                QVector<const char *> o(qMax(1, pdf_choice_widget_options(m_ctx, w, 0, nullptr)), nullptr);
                const int n = pdf_choice_widget_options(m_ctx, w, 0, o.data());
                for (int i = 0; i < n; ++i)
                    options.append(QString::fromUtf8(o[i]));
                QVector<const char *> c(qMax(1, pdf_choice_widget_value(m_ctx, w, nullptr)), nullptr);
                const int picked = pdf_choice_widget_value(m_ctx, w, c.data());
                for (int i = 0; i < picked; ++i)
                    chosen.append(QString::fromUtf8(c[i]));
                break;
            }
            case PDF_WIDGET_TYPE_SIGNATURE: type = QStringLiteral("signature"); value = bool(pdf_widget_is_signed(m_ctx, w)); break;
            default: type = QStringLiteral("button");
            }
            const fz_rect r = pdf_bound_widget(m_ctx, w);
            list.append(QVariantMap{{QStringLiteral("page"), page}, {QStringLiteral("index"), index}, {QStringLiteral("type"), type},
                                    {QStringLiteral("value"), value}, {QStringLiteral("options"), options}, {QStringLiteral("chosen"), chosen},
                                    {QStringLiteral("multiple"), type == QLatin1String("list") && (flags & PDF_CH_FIELD_IS_MULTI_SELECT)},
                                    {QStringLiteral("lines"), type == QLatin1String("text") && (flags & PDF_TX_FIELD_IS_MULTILINE)},
                                    {QStringLiteral("secret"), type == QLatin1String("text") && (flags & PDF_TX_FIELD_IS_PASSWORD)},
                                    {QStringLiteral("max"), type == QLatin1String("text") ? pdf_text_widget_max_len(m_ctx, w) : 0},
                                    {QStringLiteral("readOnly"), bool(flags & PDF_FIELD_IS_READ_ONLY)},
                                    {QStringLiteral("label"), QString::fromUtf8(pdf_annot_field_label(m_ctx, w))},
                                    {QStringLiteral("x"), r.x0}, {QStringLiteral("y"), r.y0},
                                    {QStringLiteral("w"), r.x1 - r.x0}, {QStringLiteral("h"), r.y1 - r.y0}});
        }
    }
    fz_always(m_ctx) fz_drop_page(m_ctx, p);
    fz_catch(m_ctx) {}
    if (page < m_fields.size())
        m_fields[page] = list;
}

bool PdfDocument::setField(int page, int index, const QVariant &value)
{
    const QVariantMap field = fields(page).value(index).toMap();
    if (field.isEmpty() || field[QStringLiteral("readOnly")].toBool())
        return false;
    // a field can show on several pages, and a radio button changes the others of its group
    QList<int> pages{page};
    for (int i = 0; i < m_fields.size(); ++i)
        if (i != page && !m_fields[i].isEmpty())
            pages.append(i);
    const QString type = field[QStringLiteral("type")].toString();
    QMutexLocker l(&m_lock);
    QByteArray group;                              // a radio button's name (its page comes first)
    auto nameOf = [this](pdf_annot *w) {
        char *t = pdf_load_field_name(m_ctx, pdf_annot_obj(m_ctx, w));
        const QByteArray name(t);
        fz_free(m_ctx, t);
        return name;
    };
    // the ones of a group are kids of one field, which MuPDF knows; LaTeX writes fields that only share
    // their name
    auto othersOff = [&](pdf_page *pp, int except) {
        int i = 0;
        for (pdf_annot *w = pdf_first_widget(m_ctx, pp); w; w = pdf_next_widget(m_ctx, w), ++i) {
            if (i == except || pdf_widget_type(m_ctx, w) != PDF_WIDGET_TYPE_RADIOBUTTON || nameOf(w) != group)
                continue;
            pdf_obj *o = pdf_annot_obj(m_ctx, w), *as = pdf_dict_get(m_ctx, o, PDF_NAME(AS));
            if (!as || pdf_name_eq(m_ctx, as, PDF_NAME(Off)) || pdf_dict_get(m_ctx, o, PDF_NAME(Parent)))
                continue;
            pdf_dict_put(m_ctx, o, PDF_NAME(AS), PDF_NAME(Off));
            pdf_dict_put(m_ctx, o, PDF_NAME(V), PDF_NAME(Off));
        }
    };
    const bool ok = change(l, "form field", pages, [&](pdf_page *pp, int at) {
        if (at != page) {
            if (!group.isEmpty())
                othersOff(pp, -1);
            return false;
        }
        pdf_annot *w = nthField(m_ctx, pp, index);
        if (!w)
            return false;
        if (type == QLatin1String("text")) {
            const QByteArray t = value.toString().toUtf8();
            if (!pdf_set_text_field_value(m_ctx, w, t.constData()))
                return false;
        } else if (type == QLatin1String("combo") || type == QLatin1String("list")) {
            QList<QByteArray> held;
            for (const QString &s : value.typeId() == QMetaType::QString ? QStringList{value.toString()} : value.toStringList())
                held.append(s.toUtf8());
            QVector<const char *> o;
            for (const QByteArray &b : std::as_const(held))
                o.append(b.constData());
            pdf_choice_widget_set_value(m_ctx, w, int(o.size()), o.data());
        } else if (type == QLatin1String("check") || type == QLatin1String("radio")) {
            pdf_toggle_widget(m_ctx, w);
            if (type == QLatin1String("radio")) {
                group = nameOf(w);
                othersOff(pp, index);
            }
        } else {
            return false;
        }
        pdf_update_widget(m_ctx, w);
        return true;
    });
    if (!ok)
        return false;
    {
        QMutexLocker g(&m_lock);
        for (int i : std::as_const(pages))
            readFields(i);
    }
    for (int i : std::as_const(pages))
        emit fieldsChanged(i);
    return true;
}

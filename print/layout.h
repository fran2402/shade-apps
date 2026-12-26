#pragma once

#include <QVariant>

// Where every page goes: the one answer that the preview draws and Pages::arrange writes, so that what
// is shown is what comes out. `sizes`: [{w, h}] of the document's pages, mm. `how`, all optional:
//   pages        which (0 …); without it all of them
//   pageSet      "odd" or "even": only those
//   paper        {w, h} mm, upright; without it each side is as large as its page
//   orientation  "portrait" or "landscape"; without it whichever suits the pages
//   layout       "booklet": sheets to fold in the middle · "poster": a page across several sheets
//   up           pages to a side
//   order        "down" or "rtl"; without it across, then down
//   poster       2 … : so many sheets wide and high
//   margin       mm all round
//   scaling      "fill", "none" (its own size) or "percent" (with `percent`); without it as large as fits
//   border       a line round each page
//   duplex       both sides are printed
//   reverse      last sheet first
// → the sides in the order they are printed (front, back, front … when duplex), measures in mm from the
// top left: [{ w, h, items: [{ page, x, y, w, h, cx, cy, cw, ch }] }]: the page's box on the
// side and the part of the side it stays inside of.
QVariantList layOut(const QVariantList &sizes, const QVariantMap &how);

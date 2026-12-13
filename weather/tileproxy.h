#pragma once

// shade-proxy:<https URL>: tiles from servers that send no CORS header (EUMETSAT's WMS), which the
// map page (MapLibre fetches its tiles) could not use otherwise. Qt fetches them, through the app's
// network cache, and hands the bytes to the page. Only the hosts listed in tileproxy.cpp: it is no
// open proxy.
namespace TileProxy {
void registerScheme();   // before QtWebEngineQuick::initialize()
void install();          // after the application exists
}

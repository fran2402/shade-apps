#pragma once

class QQmlEngine;

namespace Shade {
// Every request the engine makes (Image tiles, XMLHttpRequest) goes out with a User-Agent naming
// the app (the OpenStreetMap and Nominatim policies ask for one) and through a disk cache in
// ~/.cache/<app>/net, so map tiles and forecasts already fetched come back without the network.
void network(QQmlEngine &engine, const char *appName);
}

import QtQuick

// Two fingers apart or together, on a touchpad or a touchscreen: zoomed(by, at), `at` a point of `view`.
// Declared in what holds the view, not in the view.
PinchHandler {
    id: h
    required property Item view
    signal zoomed(real by, point at)
    target: null
    property real last: 1
    onActiveChanged: last = 1
    onActiveScaleChanged: {
        if (!active || activeScale <= 0) return;
        const by = activeScale / last;
        last = activeScale;
        h.zoomed(by, h.view.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y));
    }
}

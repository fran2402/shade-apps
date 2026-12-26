import QtQuick

// Seconds on a slider: tenths where most are, whole ones further on. seconds; set(seconds) => [command, params]
SizeLine {
    property alias seconds: s.size
    id: s
    looks: ""
    unit: " s"
    least: 0
    most: 600
    sizes: [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.5, 2, 2.5, 3, 4, 5, 7, 10]
}

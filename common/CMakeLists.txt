# The shared look: tokens that follow the wallpaper (the same wallcolors.py the shell runs),
# Phosphor icons and the controls every shade app uses (text, buttons, fields, sliders, switches,
# drop-downs, rows and groups, swatches): a new app imports Shade and builds from these.
qt_add_library(shadeui STATIC)

set_source_files_properties(qml/Theme.qml qml/Icons.qml qml/Signs.qml qml/Keymap.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_qml_module(shadeui
    URI Shade
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/Shade
    SOURCES
        palette.h palette.cpp
        store.h
        shade.h shade.cpp
        os.h os.cpp
        net.h net.cpp
        ai.h ai.cpp
    QML_FILES
        qml/Theme.qml
        qml/Icons.qml
        qml/Signs.qml
        qml/Icon.qml
        qml/Button.qml
        qml/IconButton.qml
        qml/Seg.qml
        qml/Field.qml
        qml/Section.qml
        qml/Divider.qml
        qml/Popup.qml
        qml/Backdrop.qml
        qml/Frost.qml
        qml/Scroll.qml
        qml/SmoothScroll.qml
        qml/Tip.qml
        qml/AppKeys.qml
        qml/Keymap.qml
        qml/Txt.qml
        qml/Slide.qml
        qml/ValueBox.qml
        qml/Toggle.qml
        qml/Drop.qml
        qml/Chip.qml
        qml/Well.qml
        qml/Note.qml
        qml/Kv.qml
        qml/Meter.qml
        qml/Group.qml
        qml/SRow.qml
        qml/Tile.qml
        qml/Swatch.qml qml/TabStrip.qml
        qml/KeyCaps.qml
        qml/ClockPicker.qml
        qml/CurveEdit.qml
        qml/Toast.qml
        qml/WebMap.qml
        qml/AiMark.qml
        qml/AiCard.qml
        qml/AiChip.qml
        qml/AiThinking.qml
        qml/AiPending.qml
        qml/AiAsk.qml
    RESOURCES
        fonts/Phosphor-Bold.ttf
        fonts/Phosphor-Fill.ttf
        fonts/Phosphor-Duotone.ttf
        img/grain.png
        web/map.html
        web/map.js
        web/maplibre-gl.js
        web/maplibre-gl.css
)

target_include_directories(shadeui PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(shadeui PUBLIC Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2)

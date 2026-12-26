find_package(Qt6 REQUIRED COMPONENTS DBus)

qt_add_executable(shade-settings main.cpp system.h system.cpp hypr.h hypr.cpp)

set_source_files_properties(Cfg.qml Ui.qml Updates.qml Col.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
file(GLOB SETTINGS_PAGES RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} ${CMAKE_CURRENT_SOURCE_DIR}/P*.qml)
list(REMOVE_ITEM SETTINGS_PAGES Page.qml)

qt_add_qml_module(shade-settings
    URI ShadeSettings
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeSettings
    QML_FILES
        Main.qml Cfg.qml Ui.qml Updates.qml Col.qml
        Page.qml HyprNote.qml BarLayout.qml
       
        Checker.qml ColorTrack.qml ColorEdit.qml
        IdleTimeline.qml
        Sec.qml Box.qml Tog.qml Opts.qml Choice.qml Sld.qml Clr.qml Chips.qml Cards.qml Btns.qml Hero.qml Masonry.qml HueRing.qml Vis.qml PaletteTrack.qml Part.qml AngleDial.qml CornerPad.qml ShadowPad.qml KelvinStrip.qml RepeatTimeline.qml PickRow.qml DurationLane.qml WallTrack.qml Two.qml Rows.qml Facts.qml ScreenPreview.qml
        ${SETTINGS_PAGES}
)

target_link_libraries(shade-settings PRIVATE Qt6::DBus Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

install(TARGETS shade-settings RUNTIME DESTINATION bin)
install(FILES shade-settings.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-settings)

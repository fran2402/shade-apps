# What the office apps share: the window, its panels and controls, and the way to the engine.
qt_add_library(shadeoffice STATIC)
qt_add_qml_module(shadeoffice
    URI ShadeOffice
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeOffice
    SOURCES office.h office.cpp app.h app.cpp
    QML_FILES
        Suite.qml FilePage.qml FindPage.qml RailButton.qml PanelPage.qml Part.qml Label.qml Choices.qml ListRow.qml
        SmallButton.qml NumBox.qml Pinch.qml Pairs.qml SlideLine.qml SwitchLine.qml Inks.qml AskCard.qml MenuCard.qml KeyTarget.qml FontField.qml
        Film.qml Sketch.qml Glimpses.qml SizeLine.qml TimeLine.qml TableGrid.qml Shelf.qml Gallery.qml Hollow.qml
)
set_target_properties(shadeoffice PROPERTIES QT_QMLCACHEGEN_ARGUMENTS "--only-bytecode")
target_include_directories(shadeoffice PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(shadeoffice PUBLIC Qt6::Quick Qt6::QuickControls2 shadeui)

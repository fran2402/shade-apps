find_package(Qt6 REQUIRED COMPONENTS Positioning WebEngineQuick)

qt_add_executable(shade-maps main.cpp)

qt_add_qml_module(shade-maps
    URI ShadeMaps
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeMaps
    QML_FILES Main.qml Geo.js Side.qml Layers.qml Panel.qml MapButton.qml
)

target_link_libraries(shade-maps PRIVATE Qt6::Positioning Qt6::WebEngineQuick Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

install(TARGETS shade-maps RUNTIME DESTINATION bin)
install(FILES shade-maps.desktop DESTINATION share/applications)

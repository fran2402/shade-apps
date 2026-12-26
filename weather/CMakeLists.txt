find_package(Qt6 REQUIRED COMPONENTS Positioning WebEngineCore WebEngineQuick)

qt_add_executable(shade-weather main.cpp tileproxy.h tileproxy.cpp)

qt_add_qml_module(shade-weather
    URI ShadeWeather
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeWeather
    QML_FILES Main.qml Wx.qml Sky.js Places.qml Card.qml Big.qml Now.qml Meteogram.qml Days.qml Details.qml
              WxMap.qml WindDial.qml Gauge.qml SunArc.qml MoonDisc.qml
    RESOURCES web/wxlayers.js
)

target_link_libraries(shade-weather PRIVATE Qt6::Positioning Qt6::WebEngineCore Qt6::WebEngineQuick Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

install(TARGETS shade-weather RUNTIME DESTINATION bin)
install(FILES shade-weather.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-weather)

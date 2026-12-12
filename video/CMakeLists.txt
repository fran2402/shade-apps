find_package(Qt6 REQUIRED COMPONENTS OpenGL)
find_package(PkgConfig REQUIRED)
pkg_check_modules(MPV REQUIRED IMPORTED_TARGET mpv)

qt_add_executable(shade-video main.cpp mpvitem.h mpvitem.cpp frames.h frames.cpp)

qt_add_qml_module(shade-video
    URI ShadeVideo
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeVideo
    QML_FILES Main.qml Seek.qml Controls.qml SubMenu.qml AudioMenu.qml Side.qml Pick.qml Head.qml
)

target_link_libraries(shade-video PRIVATE PkgConfig::MPV Qt6::OpenGL Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

install(TARGETS shade-video RUNTIME DESTINATION bin)
install(FILES shade-video.desktop DESTINATION share/applications)

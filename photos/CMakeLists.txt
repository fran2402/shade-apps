find_package(Qt6 REQUIRED COMPONENTS Concurrent)

qt_add_executable(shade-photos main.cpp editor.h editor.cpp)

qt_add_qml_module(shade-photos
    URI ShadePhotos
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadePhotos
    QML_FILES Main.qml Viewer.qml CropCanvas.qml EditPanel.qml Details.qml Strip.qml ShareMenu.qml
)

target_link_libraries(shade-photos PRIVATE Qt6::Concurrent Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

install(TARGETS shade-photos RUNTIME DESTINATION bin)
install(FILES shade-photos.desktop DESTINATION share/applications)

qt_add_executable(shade-edit main.cpp textfile.h textfile.cpp live.h live.cpp preview.h preview.cpp mathrender.h mathrender.cpp)

qt_add_qml_module(shade-edit
    URI ShadeEdit
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeEdit
    QML_FILES Main.qml Panel.qml Notice.qml Assist.qml
)

target_link_libraries(shade-edit PRIVATE Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

install(TARGETS shade-edit RUNTIME DESTINATION bin)
install(FILES shade-edit.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-edit)

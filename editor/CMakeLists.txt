qt_add_executable(shade-edit main.cpp documenthandler.h documenthandler.cpp markdownwriter.h markdownwriter.cpp
    mathrender.h mathrender.cpp)

qt_add_qml_module(shade-edit
    URI ShadeEdit
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeEdit
    QML_FILES Main.qml BlockMenu.qml
)

target_link_libraries(shade-edit PRIVATE Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

install(TARGETS shade-edit RUNTIME DESTINATION bin)
install(FILES shade-edit.desktop DESTINATION share/applications)

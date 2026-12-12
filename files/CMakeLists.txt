find_package(Qt6 REQUIRED COMPONENTS DBus)
find_package(PkgConfig REQUIRED)
pkg_check_modules(MUPDF mupdf)
if(NOT MUPDF_FOUND)
    find_path(MUPDF_INCLUDE_DIRS mupdf/fitz.h REQUIRED)
    set(MUPDF_LIBRARY_DIRS /usr/lib /usr/lib64)
endif()

qt_add_executable(shade-files main.cpp foldermodel.h foldermodel.cpp fileops.h fileops.cpp thumbs.h thumbs.cpp
    chooser.h chooser.cpp service.h service.cpp)

set_source_files_properties(Fmt.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_qml_module(shade-files
    URI ShadeFiles
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeFiles
    QML_FILES Fmt.qml Main.qml Places.qml FileView.qml Preview.qml Crumbs.qml Menu.qml
)

target_include_directories(shade-files PRIVATE ${MUPDF_INCLUDE_DIRS})
find_library(MUPDF_SHARED NAMES libmupdf.so PATHS ${MUPDF_LIBRARY_DIRS} /usr/lib /usr/lib64 NO_DEFAULT_PATH)
if(MUPDF_SHARED)
    target_link_libraries(shade-files PRIVATE ${MUPDF_SHARED})
else()
    pkg_check_modules(MUPDF_STATIC_DEPS REQUIRED freetype2 harfbuzz)
    target_link_libraries(shade-files PRIVATE ${MUPDF_STATIC_LDFLAGS} ${MUPDF_STATIC_DEPS_LIBRARIES})
endif()

target_link_libraries(shade-files PRIVATE Qt6::DBus Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

install(TARGETS shade-files RUNTIME DESTINATION bin)
install(FILES shade-files.desktop DESTINATION share/applications)

# on the session bus: "show in folder" (FileManager1) and the open / save dialogs (the file chooser
# portal; xdg-desktop-portal uses it once ~/.config/xdg-desktop-portal/*-portals.conf names "shade")
foreach(svc org.freedesktop.FileManager1 org.freedesktop.impl.portal.desktop.shade)
    configure_file(dbus/${svc}.service.in ${CMAKE_CURRENT_BINARY_DIR}/${svc}.service @ONLY)
    install(FILES ${CMAKE_CURRENT_BINARY_DIR}/${svc}.service DESTINATION share/dbus-1/services)
endforeach()
install(FILES dbus/shade.portal DESTINATION share/xdg-desktop-portal/portals)

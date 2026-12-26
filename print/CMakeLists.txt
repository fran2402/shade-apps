find_package(Qt6 REQUIRED COMPONENTS DBus)
find_library(CUPS_LIB cups REQUIRED)
find_path(CUPS_INCLUDE cups/cups.h REQUIRED)
find_path(MUPDF_INCLUDE_DIRS mupdf/fitz.h REQUIRED)
find_library(MUPDF_SHARED NAMES libmupdf.so REQUIRED)

qt_add_executable(shade-print main.cpp ask.h cups.h cups.cpp pages.h pages.cpp layout.h layout.cpp service.h service.cpp)

set_source_files_properties(Say.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_qml_module(shade-print
    URI ShadePrint
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadePrint
    QML_FILES Main.qml Dialog.qml Say.qml Choices.qml Line.qml KeyStop.qml Pick.qml Choose.qml Flip.qml Stepper.qml Paper.qml Sheets.qml
        PrinterPage.qml AddPage.qml AppsPage.qml Setup.qml Ink.qml JobRow.qml
)

target_include_directories(shade-print PRIVATE ${CUPS_INCLUDE} ${MUPDF_INCLUDE_DIRS})
target_link_libraries(shade-print PRIVATE ${CUPS_LIB} ${MUPDF_SHARED} Qt6::DBus Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

install(TARGETS shade-print RUNTIME DESTINATION bin)
install(FILES shade-print.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-print)
# what makes it every app's print dialog: setup.py says how, and Printers → Apps runs it
install(PROGRAMS setup.py queue/shade DESTINATION share/shade-print)
install(FILES queue/shade.ppd DESTINATION share/shade-print)
foreach(svc org.freedesktop.impl.portal.desktop.shade.print org.shade.Print)
    configure_file(dbus/service.in ${CMAKE_CURRENT_BINARY_DIR}/${svc}.service @ONLY)
    install(FILES ${CMAKE_CURRENT_BINARY_DIR}/${svc}.service DESTINATION share/dbus-1/services)
endforeach()
install(FILES dbus/shade-print.portal DESTINATION share/xdg-desktop-portal/portals)

include(GNUInstallDirs)
find_package(Qt6 REQUIRED COMPONENTS DBus WebEngineQuick)

qt_add_executable(shade-organizer main.cpp mailbridge.h mailbridge.cpp)

# the mail helper: next to the binary while building, in share/ once installed
target_compile_definitions(shade-organizer PRIVATE
    SHADE_ORGANIZER_HELPER="${CMAKE_INSTALL_FULL_DATADIR}/shade-organizer/organizer-mail.py")
configure_file(organizer-mail.py ${CMAKE_CURRENT_BINARY_DIR}/organizer-mail.py COPYONLY)

qt_add_qml_module(shade-organizer
    URI ShadeOrganizer
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeOrganizer
    QML_FILES Main.qml Calendar.qml Sidebar.qml MailList.qml Reader.qml Days.qml Month.qml Year.qml CalView.qml Agenda.qml Composer.qml MailAi.qml EventEdit.qml Avatar.qml MailView.qml Attachments.qml avatars.js attach.js
)

target_link_libraries(shade-organizer PRIVATE Qt6::DBus Qt6::WebEngineQuick Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

install(TARGETS shade-organizer RUNTIME DESTINATION bin)
install(PROGRAMS organizer-mail.py DESTINATION ${CMAKE_INSTALL_DATADIR}/shade-organizer)
install(FILES shade-organizer.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-organizer)

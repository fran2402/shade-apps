# shade-encode: a queue over HandBrakeCLI and ffmpeg. Builds on its own (./install.sh here); the panels' controls come from office/ui.
cmake_minimum_required(VERSION 3.21)
project(shade-encode VERSION 0.1 LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()
find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2)
qt_standard_project_setup()
add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../common common)
add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../office/ui office)

qt_add_executable(shade-encode main.cpp)
set_target_properties(shade-encode PROPERTIES QT_QMLCACHEGEN_ARGUMENTS "--only-bytecode")
target_include_directories(shade-encode PRIVATE ${CMAKE_CURRENT_SOURCE_DIR} ${CMAKE_CURRENT_SOURCE_DIR}/../office/engine)
qt_add_qml_module(shade-encode
    URI ShadeEncode
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeEncode
    SOURCES encoder.h encoder.cpp
    QML_FILES
        Main.qml Bar.qml Queue.qml Output.qml Presets.qml Preview.qml Still.qml Pick.qml Settings.qml
        FormatPage.qml VideoPage.qml PicturePage.qml FiltersPage.qml AudioPage.qml SubtitlePage.qml ChaptersPage.qml LogPage.qml
        recipe.js
)
target_link_libraries(shade-encode PRIVATE Qt6::Quick Qt6::QuickControls2 shadeoffice shadeofficeplugin shadeui shadeuiplugin)
install(TARGETS shade-encode RUNTIME DESTINATION bin)
install(FILES shade-encode.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-encode)

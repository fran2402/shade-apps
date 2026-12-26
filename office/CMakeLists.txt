# shade-write, shade-sheets, shade-slides: the storytold engines (WordCraft, GridCraft, DeckCraft; Rust,
# engine/) under one Shade window (ui/). Builds on its own: ./install.sh here.
cmake_minimum_required(VERSION 3.21)
project(shade-office VERSION 0.1 LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()
find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2)
qt_standard_project_setup()
add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../common common)
add_subdirectory(ui)

find_program(CARGO cargo HINTS $ENV{HOME}/.cargo/bin REQUIRED)
set(ENGINE_TARGET ${CMAKE_BINARY_DIR}/engine CACHE PATH "Where cargo builds the engines")

# name: write · uri: ShadeWrite · engine: word · the rest: its sources and QML
function(office_app name uri engine)
    cmake_parse_arguments(A "" "" "SOURCES;QML" ${ARGN})
    set(lib ${ENGINE_TARGET}/${engine}/release/libshade_office_${engine}.a)
    # cargo decides itself what is out of date
    add_custom_target(${engine}-engine
        COMMAND ${CMAKE_COMMAND} -E env CARGO_TARGET_DIR=${ENGINE_TARGET}/${engine} ${CARGO} build --release --lib --locked
        WORKING_DIRECTORY ${CMAKE_SOURCE_DIR}/engine/${engine}
        BYPRODUCTS ${lib}
        USES_TERMINAL)
    qt_add_executable(shade-${name} main.cpp ${A_SOURCES})
    add_dependencies(shade-${name} ${engine}-engine)
    # Bytecode, not C++: see develop/CMakeLists.txt
    set_target_properties(shade-${name} PROPERTIES QT_QMLCACHEGEN_ARGUMENTS "--only-bytecode")
    qt_add_qml_module(shade-${name} URI ${uri} VERSION 1.0 RESOURCE_PREFIX / OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/${uri} QML_FILES ${A_QML})
    target_link_libraries(shade-${name} PRIVATE Qt6::Quick Qt6::QuickControls2 shadeoffice shadeofficeplugin shadeui shadeuiplugin ${lib} dl m pthread)
    target_link_options(shade-${name} PRIVATE $<$<CONFIG:Release>:-s>)     # the engines bring many symbols
    install(TARGETS shade-${name} RUNTIME DESTINATION bin)
    install(FILES shade-${name}.desktop DESTINATION share/applications)
    include(${CMAKE_CURRENT_SOURCE_DIR}/../../icons/icon.cmake)
    shade_icon(shade-${name})
endfunction()

add_subdirectory(write)
add_subdirectory(sheets)
add_subdirectory(slides)

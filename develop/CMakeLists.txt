# shade-develop: LightCraft's raw engine (Rust, engine/) under a Shade window.
# Builds on its own (./install.sh here), so the other apps' build stays as quick as it was; it can
# also be added to the one above with add_subdirectory(develop).
cmake_minimum_required(VERSION 3.21)
if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
    project(shade-develop VERSION 0.1 LANGUAGES CXX)
    set(CMAKE_CXX_STANDARD 17)
    set(CMAKE_CXX_STANDARD_REQUIRED ON)
    if(NOT CMAKE_BUILD_TYPE)
        set(CMAKE_BUILD_TYPE Release)
    endif()
    find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2)
    qt_standard_project_setup()
    add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../common common)
endif()

find_program(CARGO cargo HINTS $ENV{HOME}/.cargo/bin REQUIRED)
set(ENGINE_TARGET ${CMAKE_CURRENT_BINARY_DIR}/engine CACHE PATH "Where cargo builds the engine")
set(ENGINE_LIB ${ENGINE_TARGET}/release/libshade_develop_engine.a)
# cargo decides itself what is out of date
add_custom_target(develop-engine
    COMMAND ${CMAKE_COMMAND} -E env CARGO_TARGET_DIR=${ENGINE_TARGET} ${CARGO} build --release --lib --locked
    WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}/engine
    BYPRODUCTS ${ENGINE_LIB}
    USES_TERMINAL)

qt_add_executable(shade-develop main.cpp develop.h develop.cpp)
add_dependencies(shade-develop develop-engine)

# Bytecode, not C++: what Qt 6.12 compiles to C++ loses writes to an object that is filled in after it was made
# (const l = {}; l.crop = true; return l), without a word.
set_target_properties(shade-develop PROPERTIES QT_QMLCACHEGEN_ARGUMENTS "--only-bytecode")
qt_add_qml_module(shade-develop
    URI ShadeDevelop
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeDevelop
    QML_FILES
        Main.qml Viewer.qml Strip.qml Rail.qml Panel.qml Side.qml Navigator.qml Snapshots.qml Marking.qml FilterPopup.qml ExportPopup.qml
        EditPanel.qml CropPanel.qml HealPanel.qml MaskPanel.qml Glimpse.qml PresetPanel.qml HistoryPanel.qml InfoPanel.qml
        CropOverlay.qml HealOverlay.qml MaskOverlay.qml
        Fold.qml Knob.qml Adjust.qml Track.qml PickRow.qml SwitchRow.qml ToneCurve.qml Grading.qml Mixer.qml
)

target_link_libraries(shade-develop PRIVATE Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin ${ENGINE_LIB} dl m pthread)

target_link_options(shade-develop PRIVATE $<$<CONFIG:Release>:-s>)     # the engine brings many symbols

install(TARGETS shade-develop RUNTIME DESTINATION bin)
install(FILES shade-develop.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-develop)

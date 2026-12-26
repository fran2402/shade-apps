# shade-film: FilmCraft's engine (Rust, engine/) under a Shade window. Builds on its own (./install.sh here). What it shares with the office apps (the way to the
# engine, the panels' controls) comes from office/ui.
cmake_minimum_required(VERSION 3.21)
project(shade-film VERSION 0.1 LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()
find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2)
qt_standard_project_setup()
add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../common common)
add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../office/ui office)

find_program(CARGO cargo HINTS $ENV{HOME}/.cargo/bin REQUIRED)
set(ENGINE_TARGET ${CMAKE_BINARY_DIR}/engine CACHE PATH "Where cargo builds the engine")
set(ENGINE_LIB ${ENGINE_TARGET}/release/libshade_film_engine.a)
# cargo decides itself what is out of date
add_custom_target(film-engine
    COMMAND ${CMAKE_COMMAND} -E env CARGO_TARGET_DIR=${ENGINE_TARGET} ${CARGO} build --release --lib --locked
    WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}/engine
    BYPRODUCTS ${ENGINE_LIB}
    USES_TERMINAL)

qt_add_executable(shade-film main.cpp wave.h wave.cpp)
add_dependencies(shade-film film-engine)
# Bytecode, not C++: see develop/CMakeLists.txt
set_target_properties(shade-film PROPERTIES QT_QMLCACHEGEN_ARGUMENTS "--only-bytecode")
set_source_files_properties(../encode/recipe.js PROPERTIES QT_RESOURCE_ALIAS recipe.js)     # the presets of shade-encode
qt_add_qml_module(shade-film
    URI ShadeFilm
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeFilm
    QML_FILES
        ../encode/recipe.js
        About.qml Second.qml Search.qml Letters.qml Bar.qml Cameras.qml Trim.qml Compare.qml Slip.qml ScriptPage.qml Table.qml Board.qml Project.qml LaneLine.qml Around.qml Carrier.qml Clip.qml ClipPage.qml ColorCard.qml ColorLine.qml
        ColorPage.qml Curve.qml EffectCard.qml EffectsPage.qml ExportPage.qml FilesPage.qml
        Finder.qml FormCard.qml FormField.qml Handles.qml HistoryPage.qml Ink.qml KeyStrip.qml
        LutDrop.qml Main.qml MarkersPage.qml MaskLine.qml MediaPage.qml MixerPage.qml Monitor.qml
        Monitors.qml NameCard.qml Outline.qml ParamLine.qml Plate.qml PrefLine.qml Sample.qml Scope.qml
        Scrub.qml SequencePage.qml Settings.qml SoundPage.qml Start.qml Thumb.qml Timeline.qml
        TitlePart.qml TitlesPage.qml TrackHead.qml VoicePage.qml Wheel.qml WordsPage.qml Writing.qml
)
target_link_libraries(shade-film PRIVATE Qt6::Quick Qt6::QuickControls2 shadeoffice shadeofficeplugin shadeui shadeuiplugin ${ENGINE_LIB} asound dl m pthread)
target_link_options(shade-film PRIVATE $<$<CONFIG:Release>:-s> -Wl,--gc-sections)     # the engines bring much that isn't used
include(CheckLinkerFlag)
check_linker_flag(CXX "-fuse-ld=lld" HAVE_LLD)       # a minute less, where it is there
if(HAVE_LLD)
    target_link_options(shade-film PRIVATE -fuse-ld=lld)
endif()
install(TARGETS shade-film RUNTIME DESTINATION bin)
install(FILES shade-film.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-film)

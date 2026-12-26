# shade-audio: SoundCraft's engine (Rust, engine/) under a Shade window. Builds on its own (./install.sh here). What it shares with the office apps (the way to the
# engine, the panels' controls) comes from office/ui.
cmake_minimum_required(VERSION 3.21)
project(shade-audio VERSION 0.1 LANGUAGES CXX)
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
set(ENGINE_LIB ${ENGINE_TARGET}/release/libshade_audio_engine.a)
# cargo decides itself what is out of date
add_custom_target(audio-engine
    COMMAND ${CMAKE_COMMAND} -E env CARGO_TARGET_DIR=${ENGINE_TARGET} ${CARGO} build --release --lib --locked
    WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}/engine
    BYPRODUCTS ${ENGINE_LIB}
    USES_TERMINAL)

qt_add_executable(shade-audio main.cpp wave.h wave.cpp)
add_dependencies(shade-audio audio-engine)
# Bytecode, not C++: see develop/CMakeLists.txt
set_target_properties(shade-audio PROPERTIES QT_QMLCACHEGEN_ARGUMENTS "--only-bytecode")
qt_add_qml_module(shade-audio
    URI ShadeAudio
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeAudio
    QML_FILES
        AutoLane.qml Bar.qml ClipPage.qml Clip.qml EffectCard.qml EffectsPage.qml EqCurve.qml ExportPage.qml FactLine.qml Fader.qml Finder.qml FormCard.qml
        FormField.qml HistoryPage.qml LevelBar.qml Main.qml MarkersPage.qml MediaPage.qml MixerPage.qml NameCard.qml
        ParamLine.qml Plate.qml RackPage.qml AnalysisPage.qml RestorePage.qml Settings.qml Start.qml Timeline.qml TrackHead.qml Transport.qml
)
target_link_libraries(shade-audio PRIVATE Qt6::Quick Qt6::QuickControls2 shadeoffice shadeofficeplugin shadeui shadeuiplugin ${ENGINE_LIB} asound dl m pthread)
target_link_options(shade-audio PRIVATE $<$<CONFIG:Release>:-s> -Wl,--gc-sections)     # the engines bring much that isn't used
include(CheckLinkerFlag)
check_linker_flag(CXX "-fuse-ld=lld" HAVE_LLD)       # a minute less, where it is there
if(HAVE_LLD)
    target_link_options(shade-audio PRIVATE -fuse-ld=lld)
endif()
install(TARGETS shade-audio RUNTIME DESTINATION bin)
install(FILES shade-audio.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-audio)

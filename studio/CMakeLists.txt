# shade-studio: PhotoCraft's and VectorCraft's engines (Rust, engine/) on one document, under a Shade
# window. Builds on its own (./install.sh here). What it shares with the office apps (the way to the
# engine, the panels' controls) comes from office/ui.
cmake_minimum_required(VERSION 3.21)
project(shade-studio VERSION 0.1 LANGUAGES CXX)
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
set(ENGINE_LIB ${ENGINE_TARGET}/release/libshade_studio_engine.a)
# cargo decides itself what is out of date
add_custom_target(studio-engine
    COMMAND ${CMAKE_COMMAND} -E env CARGO_TARGET_DIR=${ENGINE_TARGET} ${CARGO} build --release --lib --locked
    WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}/engine
    BYPRODUCTS ${ENGINE_LIB}
    USES_TERMINAL)

qt_add_executable(shade-studio main.cpp easel.h easel.cpp native.h native.cpp)
add_dependencies(shade-studio studio-engine)
# Bytecode, not C++: see develop/CMakeLists.txt
set_target_properties(shade-studio PROPERTIES QT_QMLCACHEGEN_ARGUMENTS "--only-bytecode")
set_source_files_properties(Tools.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_qml_module(shade-studio
    URI ShadeStudio
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadeStudio
    QML_FILES
        Main.qml Start.qml Board.qml CropOverlay.qml ToolRail.qml Tools.qml Side.qml Layers.qml
        EditPage.qml AdjustPage.qml FilterPage.qml EffectPage.qml HistoryPage.qml CanvasPage.qml
        Trial.qml Find.qml Sample.qml LookPage.qml StackList.qml TypePage.qml PlacePage.qml LetterParts.qml LineParts.qml KitPage.qml RecolorPage.qml ShapeParts.qml LayerParts.qml Guides.qml
        Offer.qml Glimpse.qml CurveBox.qml ColorLine.qml ColorCard.qml Ink.qml ExportCard.qml
        Ramp.qml Histogram.qml ViewCard.qml Overview.qml Second.qml InsideBar.qml Pull.qml Notes.qml Tabs.qml PrefsCard.qml
        BoardsPage.qml ChannelsPage.qml StepsPart.qml MotionPage.qml PrintPage.qml ListPart.qml TextParts.qml NetParts.qml HeldParts.qml
        OptionsBar.qml Quicks.qml Pins.qml BarValue.qml Tips.qml StatusBar.qml Paper.qml PanelRail.qml Commands.qml Acts.qml Spread.qml SelectsPage.qml PathPage.qml TracePage.qml StylesPage.qml AssetsPage.qml BoardParts.qml
        StrokePage.qml GuidesPage.qml NavPage.qml InfoPage.qml FadeParts.qml MixParts.qml UniteParts.qml AlignParts.qml TaskBar.qml
    RESOURCES checker.png
)
target_link_libraries(shade-studio PRIVATE Qt6::Quick Qt6::QuickControls2 shadeoffice shadeofficeplugin shadeui shadeuiplugin ${ENGINE_LIB} dl m pthread)
target_link_options(shade-studio PRIVATE $<$<CONFIG:Release>:-s> -Wl,--gc-sections)     # the engines bring much that isn't used
include(CheckLinkerFlag)
check_linker_flag(CXX "-fuse-ld=lld" HAVE_LLD)       # a minute less, where it is there
if(HAVE_LLD)
    target_link_options(shade-studio PRIVATE -fuse-ld=lld)
endif()
install(TARGETS shade-studio RUNTIME DESTINATION bin)
install(FILES shade-studio.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-studio)

find_package(PkgConfig REQUIRED)
pkg_check_modules(MUPDF mupdf)
if(NOT MUPDF_FOUND)
    # some packages ship the headers and library without a mupdf.pc
    find_path(MUPDF_INCLUDE_DIRS mupdf/fitz.h REQUIRED)
    set(MUPDF_LIBRARY_DIRS /usr/lib /usr/lib64)
endif()

qt_add_executable(shade-pdf main.cpp pdfdocument.h pdfdocument.cpp pdfpages.cpp pdfforms.cpp pageprovider.h pageprovider.cpp)

qt_add_qml_module(shade-pdf
    URI ShadePdf
    VERSION 1.0
    RESOURCE_PREFIX /
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/ShadePdf
    QML_FILES Main.qml PageView.qml Sidebar.qml DocAsk.qml OrganizePages.qml Present.qml Signature.qml Inks.qml
)

target_include_directories(shade-pdf PRIVATE ${MUPDF_INCLUDE_DIRS})

# Arch ships libmupdf.so; distributions with only the static archive need its private deps too
find_library(MUPDF_SHARED NAMES libmupdf.so PATHS ${MUPDF_LIBRARY_DIRS} /usr/lib /usr/lib64 NO_DEFAULT_PATH)
if(MUPDF_SHARED)
    target_link_libraries(shade-pdf PRIVATE ${MUPDF_SHARED})
else()
    pkg_check_modules(MUPDF_STATIC_DEPS REQUIRED freetype2 harfbuzz)
    target_link_libraries(shade-pdf PRIVATE ${MUPDF_STATIC_LDFLAGS} ${MUPDF_STATIC_DEPS_LIBRARIES})
endif()

target_link_libraries(shade-pdf PRIVATE Qt6::Quick Qt6::QuickControls2 shadeui shadeuiplugin)

# the engine alone (tests/document_test.cpp says how to run it)
qt_add_executable(pdf_test EXCLUDE_FROM_ALL tests/document_test.cpp pdfdocument.h pdfdocument.cpp pdfpages.cpp pdfforms.cpp)
target_include_directories(pdf_test PRIVATE ${MUPDF_INCLUDE_DIRS})
target_link_libraries(pdf_test PRIVATE Qt6::Quick)
if(MUPDF_SHARED)
    target_link_libraries(pdf_test PRIVATE ${MUPDF_SHARED})
else()
    target_link_libraries(pdf_test PRIVATE ${MUPDF_STATIC_LDFLAGS} ${MUPDF_STATIC_DEPS_LIBRARIES})
endif()

install(TARGETS shade-pdf RUNTIME DESTINATION bin)
install(FILES shade-pdf.desktop DESTINATION share/applications)
include(${CMAKE_CURRENT_SOURCE_DIR}/../icons/icon.cmake)
shade_icon(shade-pdf)

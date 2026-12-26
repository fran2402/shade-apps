# shade-ai: the local index (search by meaning, ask across apps) and shade-transcribe (whisper,
# installed on first use into ~/.local/share/shade/ai/whisper).
find_package(Qt6 REQUIRED COMPONENTS Sql Gui)

qt_add_executable(shade-ai main.cpp index.h index.cpp)
target_link_libraries(shade-ai PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Sql)

install(TARGETS shade-ai RUNTIME DESTINATION bin)
install(PROGRAMS shade-transcribe DESTINATION bin)
install(FILES transcribe.py DESTINATION share/shade/ai)
install(FILES systemd/shade-ai-index.service systemd/shade-ai-index.timer DESTINATION share/systemd/user)

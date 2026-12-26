# shade_icon(shade-pdf): install an app's icon. 32 px and below have a simpler drawing of their own.
# The drawings come from concepts/make5.py; apps/update.sh copies them here.
set(SHADE_ICONS ${CMAKE_CURRENT_LIST_DIR}/apps)
function(shade_icon name)
    install(FILES ${SHADE_ICONS}/${name}.svg DESTINATION share/icons/hicolor/scalable/apps)
    foreach(px 16x16 24x24 32x32)
        install(FILES ${SHADE_ICONS}/small/${name}.svg DESTINATION share/icons/hicolor/${px}/apps)
    endforeach()
endfunction()

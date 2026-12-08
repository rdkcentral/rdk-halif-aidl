include(GNUInstallDirs)

get_filename_component(BINDER_LIBRARY_DIR "${Binder_LIBRARY}" DIRECTORY)
get_filename_component(UTILS_LIBRARY_DIR "${AndroidUtils_LIBRARY}" DIRECTORY)
set(_pkgconfig_prefix "$ENV{PKG_CONFIG_SYSROOT_DIR}${CMAKE_INSTALL_PREFIX}")
file(RELATIVE_PATH BINDER_LIBRARY_DIR "${_pkgconfig_prefix}" "${BINDER_LIBRARY_DIR}")
file(RELATIVE_PATH UTILS_LIBRARY_DIR "${_pkgconfig_prefix}" "${UTILS_LIBRARY_DIR}")
file(RELATIVE_PATH BINDER_INCLUDE_DIR "${_pkgconfig_prefix}" "${Binder_INCLUDE_DIR}")
file(RELATIVE_PATH UTILS_INCLUDE_DIR "${_pkgconfig_prefix}" "${AndroidUtils_INCLUDE_DIR}")
file(STRINGS "${PROJECT_SOURCE_DIR}/binder_sdk.version" BINDER_SDK_VERSION REGEX "^[^# \t]")

foreach(_pc_file IN ITEMS binder utils base cutils log)
    configure_file(
        "${CMAKE_CURRENT_SOURCE_DIR}/${_pc_file}.pc"
        "${CMAKE_CURRENT_BINARY_DIR}/${_pc_file}.pc"
        @ONLY
    )
    install(
        FILES "${CMAKE_CURRENT_BINARY_DIR}/${_pc_file}.pc"
        DESTINATION "${CMAKE_INSTALL_LIBDIR}/pkgconfig"
    )
endforeach()

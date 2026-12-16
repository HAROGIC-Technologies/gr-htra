set(CMAKE_POSITION_INDEPENDENT_CODE ON)

add_library(gnuradio-htra_device SHARED
    htra_source_impl.cc
)

target_include_directories(gnuradio-htra_device
    PUBLIC
        $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/../include>
        $<INSTALL_INTERFACE:include>
)

target_link_libraries(gnuradio-htra_device
    PUBLIC
        gnuradio-runtime
        ${GNURADIO_ALL_LIBRARIES}
    PRIVATE
        HTRAAPI::htraapi
        ${CMAKE_DL_LIBS}
)

set_target_properties(gnuradio-htra_device PROPERTIES
    VERSION ${PROJECT_VERSION}
    SOVERSION 1
    BUILD_RPATH "${HTRAAPI_LIBRARY_DIR}"
    INSTALL_RPATH "${HTRAAPI_INSTALL_ROOT}/lib"
    INSTALL_RPATH_USE_LINK_PATH FALSE
)

# Resolve indirect SDK dependencies at link time without a global library path.
target_link_options(gnuradio-htra_device PRIVATE
    "LINKER:-rpath-link,${HTRAAPI_LIBRARY_DIR}"
    "LINKER:--disable-new-dtags"
)
target_compile_definitions(gnuradio-htra_device PRIVATE
    HTRA_PRIVATE_SDK_LIBRARY="${HTRAAPI_INSTALL_ROOT}/lib/libhtraapi.so.0"
)

install(TARGETS gnuradio-htra_device
    LIBRARY DESTINATION lib
    ARCHIVE DESTINATION lib
    RUNTIME DESTINATION bin
)

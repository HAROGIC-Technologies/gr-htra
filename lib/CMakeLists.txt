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
)

set_target_properties(gnuradio-htra_device PROPERTIES
    VERSION ${PROJECT_VERSION}
    SOVERSION 1
)

install(TARGETS gnuradio-htra_device
    LIBRARY DESTINATION lib
    ARCHIVE DESTINATION lib
    RUNTIME DESTINATION bin
)

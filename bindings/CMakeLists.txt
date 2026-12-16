find_package(pybind11 REQUIRED)

pybind11_add_module(htra_source MODULE
    htra_source_pybind.cc
)

target_link_libraries(htra_source
    PRIVATE gnuradio-htra_device
)

# Locate the matching OOT module even with a non-default install prefix.
set_target_properties(htra_source PROPERTIES
    INSTALL_RPATH "${CMAKE_INSTALL_PREFIX}/lib"
    INSTALL_RPATH_USE_LINK_PATH FALSE
)

install(
    TARGETS htra_source DESTINATION ${GR_PYTHON_DIR}
)

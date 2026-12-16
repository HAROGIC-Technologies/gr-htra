#ifndef INCLUDED_HTRA_SDK_GUARD_H
#define INCLUDED_HTRA_SDK_GUARD_H

#include <htra_api.h>
#include <dlfcn.h>
#include <sys/stat.h>
#include <stdexcept>
#include <string>

namespace gr {
namespace htra_device {

// An already-loaded library with the same SONAME can override an ELF RPATH.
// Refuse to open a device if any API entry point resolves to another library.
inline void check_htra_api_symbol(const char* name, const void* address)
{
    Dl_info info{};
    struct stat expected{}, actual{};
    if (stat(HTRA_PRIVATE_SDK_LIBRARY, &expected) != 0 ||
        dladdr(address, &info) == 0 || !info.dli_fname ||
        stat(info.dli_fname, &actual) != 0 ||
        expected.st_dev != actual.st_dev || expected.st_ino != actual.st_ino) {
        throw std::runtime_error(std::string("HTRA API library conflict: ") + name +
            " resolved to " + (info.dli_fname ? info.dli_fname : "<unknown>") +
            "; expected " + HTRA_PRIVATE_SDK_LIBRARY +
            ". Close other HTRA/Soapy modules and restart GNU Radio.");
    }
}

inline void verify_private_htra_api()
{
    check_htra_api_symbol("Device_Open", reinterpret_cast<const void*>(&Device_Open));
    check_htra_api_symbol("Device_Close", reinterpret_cast<const void*>(&Device_Close));
    check_htra_api_symbol("IQS_ProfileDeInit", reinterpret_cast<const void*>(&IQS_ProfileDeInit));
    check_htra_api_symbol("IQS_Configuration", reinterpret_cast<const void*>(&IQS_Configuration));
    check_htra_api_symbol("IQS_BusTriggerStart", reinterpret_cast<const void*>(&IQS_BusTriggerStart));
    check_htra_api_symbol("IQS_GetIQStream_PM1", reinterpret_cast<const void*>(&IQS_GetIQStream_PM1));
}

} // namespace htra_device
} // namespace gr
#endif

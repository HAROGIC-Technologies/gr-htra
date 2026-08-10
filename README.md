# gr-htra for GNU Radio 3.10

`gr-htra` is a GNU Radio out-of-tree (OOT) source module for HTRA receivers. This package targets GNU Radio 3.10-class systems and includes fallback HTRA runtime libraries for **AArch64/ARM64**, **ARMv7/armhf**, and **x86_64**.

The installer follows a **local-library-first policy**:

1. Search the target system for an already-installed, architecture-compatible `libhtraapi.so*`.
2. If a compatible local HTRA API is found, use it directly and do not install the bundled runtime libraries.
3. If no compatible local HTRA API exists, install the matching library set from `htraapi/lib/<architecture>/` into `/usr/local/lib`, refresh `ldconfig`, and build against that installed copy.

This allows device images that already provide their own HTRA API version (for example `0.55.82` or `0.55.84`) to keep using that version, while new systems can fall back to the libraries shipped with this package.

## Supported Architectures

The package maps the host architecture as follows:

| `uname -m` | Bundled fallback directory |
|---|---|
| `aarch64`, `arm64` | `htraapi/lib/aarch64/` |
| `armv7l`, `armv7`, `armhf` | `htraapi/lib/armv7/` |
| `x86_64`, `amd64` | `htraapi/lib/x86_64/` |

The installer validates ELF architecture before selecting or installing a library. A library for a different CPU architecture is ignored as a local candidate and cannot be used as the bundled fallback.

## Target Environment

- Linux
- GNU Radio 3.10 is the intended target; CMake requires GNU Radio 3.9 or newer
- Python 3
- pybind11
- CMake 3.16 or newer
- GCC/G++ with C++17 support
- One of the supported CPU architectures listed above

## Package Contents

- `lib/` - GNU Radio C++ block implementation
- `include/` - public GNU Radio block headers
- `bindings/` - Python 3 / pybind11 bindings
- `grc/` - GNU Radio Companion block definition
- `htraapi/include/` - HTRA API headers
- `htraapi/configs/` - USB configuration and udev rules
- `htraapi/lib/aarch64/` - bundled ARM64 fallback runtime libraries
- `htraapi/lib/armv7/` - bundled ARMv7 fallback runtime libraries
- `htraapi/lib/x86_64/` - bundled x86_64 fallback runtime libraries
- `CalFile/` - calibration-file staging directory
- `Examples/ADS-B/` - ADS-B example and dependency installer
- `Examples/WLAN/` - WLAN/IEEE 802.11 example and dependency installer
- `install.sh` - main build/install helper
- `verify_install.sh` - installation verification helper
- `CopyCalFile.sh` - calibration-file installer
- `uninstall.sh` - safe GNU Radio module uninstaller

## HTRA API Selection Policy

### 1. Existing local library is preferred

`install.sh` first checks `ldconfig` and common system library directories for `libhtraapi.so*`. Versioned files are accepted even if the development symlink `libhtraapi.so` does not exist.

Typical local libraries include:

```text
/usr/lib/libhtraapi.so.0.55.82
/usr/lib/libhtraapi.so.0.55.84
/usr/local/lib/libhtraapi.so.0.x.x
```

The exact version number is not hard-coded. If a compatible local library is found, the installer prints:

```text
[HTRA] Using existing local HTRA API: /path/to/libhtraapi.so.x.y.z
[HTRA] Library source:   local
```

No files from `htraapi/lib/` are installed in this case.

### 2. Bundled fallback is used only when local HTRA API is absent

If no architecture-compatible local `libhtraapi` is found, the installer selects the matching architecture directory under:

```text
htraapi/lib/
```

For example, on AArch64:

```text
htraapi/lib/aarch64/
```

The matching bundled runtime libraries are installed into:

```text
/usr/local/lib
```

The installer also creates the required runtime/linker symlinks, including:

```text
libhtraapi.so.0 -> libhtraapi.so.0.x.y
libhtraapi.so   -> libhtraapi.so.0
libusb-1.0.so.0 -> libusb-1.0.so.0.x.y
libgomp.so.1    -> libgomp.so.1.x.y
```

It then runs `ldconfig` and verifies that all HTRA API runtime dependencies can be resolved.

> If a compatible local HTRA API exists but has missing runtime dependencies, the installer reports the missing dependencies instead of silently replacing the device-provided library with the bundled version.

## Recommended Build Dependencies

On Debian/Ubuntu-family GNU Radio 3.10 systems, install the development environment first:

```bash
sudo apt update
sudo apt install -y \
    build-essential \
    cmake \
    gnuradio \
    gnuradio-dev \
    python3-dev \
    pybind11-dev \
    pkg-config \
    file
```

Package names may differ on other distributions.

## Installation

From the extracted project directory:

```bash
chmod +x install.sh verify_install.sh uninstall.sh CopyCalFile.sh
./install.sh
```

Run `install.sh` as a normal user. It requests `sudo` only for system installation operations.

During installation, look for these lines to confirm which HTRA API was selected:

```text
[HTRA] Selected library: ...
[HTRA] Library source:   local
```

or, on a system with no local HTRA API:

```text
[HTRA] No compatible local libhtraapi was found.
[HTRA] Installing bundled ... libraries from .../htraapi/lib/<architecture>
[HTRA] Library source:   bundled
```

The script passes the exact selected HTRA API path to CMake, preventing CMake from accidentally switching from a device-provided local library to a bundled library.

## Verify the Installation

Run:

```bash
./verify_install.sh
```

The verification script checks:

- supported system architecture
- architecture-compatible HTRA API library
- HTRA API runtime dependencies
- GNU Radio HTRA shared library
- exported `htra_source::make()` symbol
- Python 3 binding import
- GNU Radio Companion block definition

You can also test the Python binding directly:

```bash
python3 -c "import htra_source; print(htra_source.__file__)"
```

## GNU Radio Companion

Start GNU Radio Companion:

```bash
gnuradio-companion
```

Search for:

```text
HTRA
```

The installed source block is labeled `HTRA: IQ Source`.

## Optional ADS-B Example Dependencies

The ADS-B example is under:

```text
Examples/ADS-B/
```

Install its additional GNU Radio dependencies with:

```bash
cd Examples/ADS-B
chmod +x install_adsb.sh
./install_adsb.sh
```

The helper installs/builds the ADS-B OOT module required by the GNU Radio 3.10 example. Run it as a normal user; it requests `sudo` internally where required.

After installation:

```bash
gnuradio-companion ADSB_demod.grc
```

or:

```bash
python3 adsb_rx.py
```

## Optional WLAN / IEEE 802.11 Example Dependencies

The WLAN example is under:

```text
Examples/WLAN/
```

Install its dependencies with:

```bash
cd Examples/WLAN
chmod +x install_wifi.sh
sudo ./install_wifi.sh
```

The WLAN helper installs/builds `gr-foo`, `gr-ieee802-11`, and the related GNU Radio/Python dependencies used by the example.

After installation:

```bash
gnuradio-companion WLAN_demod.grc
```

or:

```bash
python3 wifi_rx.py
```

> The supplied ADS-B and WLAN flowgraphs may contain a `Soapy Custom Source`. To receive directly through this HTRA OOT module, replace or reconfigure the source as `HTRA: IQ Source` and adjust the sample-rate chain as required.

## Calibration Files

Place the device calibration `.txt` files in:

```text
CalFile/
```

Then run:

```bash
./CopyCalFile.sh
```

The calibration files are installed under:

```text
/bin/CalFile
```

## Uninstallation

Remove the GNU Radio HTRA module with:

```bash
./uninstall.sh
```

The uninstaller intentionally **does not remove HTRA API/runtime libraries**, regardless of whether they were originally supplied by the device image or installed from `htraapi/lib/`. This avoids deleting libraries that may be required by other HTRA applications.

## Troubleshooting

### CMake cannot find GNU Radio

Check:

```bash
gnuradio-config-info --version
```

Install the distribution's GNU Radio development package if `GnuradioConfig.cmake` is missing.

### A local HTRA API exists but is ignored

Check its architecture:

```bash
file -L /path/to/libhtraapi.so.0.x.y
```

It must match the current host architecture. An x86_64 library is intentionally ignored on ARM64, and vice versa.

### Confirm which HTRA API the linker knows

```bash
ldconfig -p | grep htraapi
```

### Missing runtime dependencies

Check:

```bash
ldd /path/to/libhtraapi.so.0.x.y | grep 'not found'
```

If a local/device-provided HTRA API is selected, repair its dependencies rather than deleting it merely to force bundled fallback.

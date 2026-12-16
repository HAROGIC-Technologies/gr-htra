# gr-htra for GNU Radio 3.10

`gr-htra` integrates **HAROGIC HTRA receivers** with **GNU Radio** through a dedicated out-of-tree (OOT) source module. The `HTRA: IQ Source` block provides a direct interface between GNU Radio flowgraphs and the HTRA API for receiving IQ data.

The package targets GNU Radio 3.10 and includes HTRA API runtime libraries for **x86_64**, **AArch64/ARM64**, and **ARMv7/armhf**. The installer prefers an architecture-compatible HTRA API already installed on the target system and uses the bundled libraries when no compatible local library is available.

## Contents

- [How it works](#how-it-works)
- [Features](#features)
- [System requirements](#system-requirements)
- [Repository layout](#repository-layout)
- [Before installation](#before-installation)
- [Installation](#installation)
- [Verify the installation](#verify-the-installation)
- [GNU Radio usage](#gnu-radio-usage)
- [GNU Radio examples](#gnu-radio-examples)
- [WLAN extension](#wlan-extension)
- [ADS-B extension](#ads-b-extension)
- [Uninstallation](#uninstallation)
- [Troubleshooting](#troubleshooting)

## How it works

The software stack consists of three main layers:

1. **GNU Radio application layer** — GNU Radio Companion flowgraphs and signal-processing applications.
2. **HTRA source and API layer** — the dedicated GNU Radio source block and the HTRA API used to receive IQ data.
3. **HAROGIC hardware layer** — the receiver supplying IQ samples to the host.

```text
      GNU Radio flowgraph
              ^
              |
       HTRA: IQ Source
              ^
              |
           HTRA API
              ^
              |
       HAROGIC receiver
```

The receiver is accessed through the native `HTRA: IQ Source` OOT block.

## Features

- Dedicated GNU Radio OOT source block for HAROGIC HTRA receivers
- Receive-only IQ streaming through the HTRA API
- C++ block implementation and Python 3 bindings
- GNU Radio Companion block integration
- Support for x86_64, AArch64/ARM64, and ARMv7/armhf
- Automatic host architecture detection and ELF architecture validation
- Existing local HTRA API preferred, with bundled runtime libraries available as a fallback
- Separate calibration-file installer
- Optional WLAN and ADS-B examples and extension installers
- Installation verification and module uninstallation helpers

## System requirements

| Item | Requirement |
| --- | --- |
| Operating system | Linux |
| GNU Radio | 3.10 target; CMake requires 3.9 or later |
| Python | Python 3 |
| Python bindings | pybind11 |
| CMake | 3.16 or later |
| Compiler | GCC/G++ with C++17 support |
| CPU architecture | x86_64, AArch64/ARM64, or ARMv7/armhf |

The installer maps the host architecture to the following bundled library directories:

| `uname -m` | Bundled library directory |
| --- | --- |
| `x86_64`, `amd64` | `htraapi/lib/x86_64/` |
| `aarch64`, `arm64` | `htraapi/lib/aarch64/` |
| `armv7l`, `armv7`, `armhf` | `htraapi/lib/armv7/` |

A library built for a different CPU architecture cannot be selected as a local library or used as the bundled fallback.

### PX users

For PX devices with a Linux operating system and an existing compatible HTRA API, the installer can use the device-provided library directly without installing the bundled runtime libraries.

Follow the same installation procedure as for a standard Linux host. Install the calibration files separately if required.

## Repository layout

```text
gr-htra/
├── install.sh
├── verify_install.sh
├── uninstall.sh
├── CopyCalFile.sh
├── README.md
├── lib/
├── include/
├── bindings/
├── grc/
├── CalFile/
├── htraapi/
│   ├── include/
│   ├── configs/
│   └── lib/
│       ├── x86_64/
│       ├── aarch64/
│       └── armv7/
└── Examples/
    ├── WLAN/
    │   └── install_wifi.sh
    └── ADS-B/
        └── install_adsb.sh
```

| Directory or file | Description |
| --- | --- |
| `lib/` | GNU Radio C++ block implementation |
| `include/` | Public GNU Radio block headers |
| `bindings/` | Python 3 / pybind11 bindings |
| `grc/` | GNU Radio Companion block definition |
| `htraapi/` | HTRA API headers, runtime libraries, USB configuration, and udev rules |
| `CalFile/` | Device calibration-file staging directory |
| `Examples/` | GNU Radio example flowgraphs and extension installers |
| `install.sh` | Main build and installation script |
| `verify_install.sh` | Installation verification script |
| `CopyCalFile.sh` | Calibration-file installation script |
| `uninstall.sh` | GNU Radio module uninstallation script |

## Before installation

### 1. Check the system architecture

```bash
uname -m
```

Confirm that the result matches one of the supported architectures listed in [System requirements](#system-requirements).

### 2. Install the build dependencies

On Debian/Ubuntu-family systems, install the required development packages:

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

Package names may differ on other Linux distributions.

### 3. Install the calibration files

If calibration files need to be installed, copy the `.txt` files supplied with the receiver into:

```text
CalFile/
```

From the project root, run:

```bash
chmod +x CopyCalFile.sh
./CopyCalFile.sh
```

The calibration files are installed under:

```text
/bin/CalFile
```

## Installation

From the extracted project directory:

```bash
chmod +x install.sh verify_install.sh uninstall.sh CopyCalFile.sh
./install.sh
```

Run `install.sh` as a normal user. The script requests `sudo` internally for system installation operations.

The installer performs the following steps:

1. Detects the host CPU architecture.
2. Searches `ldconfig` and common system library directories for an architecture-compatible HTRA API.
3. Selects the existing local library when available, or installs the matching bundled runtime libraries when no compatible local library is found.
4. Verifies the selected library's runtime dependencies.
5. Passes the selected HTRA API path to CMake and builds and installs the GNU Radio OOT module.

### HTRA API selection

The installer follows a **local-library-first policy**.

#### Existing local HTRA API

An architecture-compatible local library is preferred, including versioned libraries without an unversioned `libhtraapi.so` development symlink. Typical paths are:

```text
/usr/lib/libhtraapi.so.0.55.82
/usr/lib/libhtraapi.so.0.55.84
/usr/local/lib/libhtraapi.so.0.x.x
```

The version number is not hard-coded. When a compatible local library is selected, the installer reports:

```text
[HTRA] Using existing local HTRA API: /path/to/libhtraapi.so.x.y.z
[HTRA] Library source:   local
```

No bundled runtime libraries are installed in this case.

#### Bundled HTRA API

If no architecture-compatible local HTRA API is available, the installer selects the matching library set from:

```text
htraapi/lib/<architecture>/
```

The runtime libraries are installed into `/usr/local/lib`. Required linker and runtime symlinks are created, for example:

```text
libhtraapi.so.0 -> libhtraapi.so.0.x.y
libhtraapi.so   -> libhtraapi.so.0
libusb-1.0.so.0 -> libusb-1.0.so.0.x.y
libgomp.so.1    -> libgomp.so.1.x.y
```

The installer refreshes `ldconfig` and checks the runtime dependencies. The installation output includes:

```text
[HTRA] No compatible local libhtraapi was found.
[HTRA] Installing bundled ... libraries from .../htraapi/lib/<architecture>
[HTRA] Library source:   bundled
```

> If a compatible local HTRA API has missing runtime dependencies, the installer reports the missing dependencies instead of replacing the device-provided library with the bundled version.

## Verify the installation

### Run the verification script

```bash
./verify_install.sh
```

The script checks:

- Host architecture and HTRA API compatibility
- HTRA API runtime dependencies
- GNU Radio HTRA shared library
- Exported `htra_source::make()` symbol
- Python 3 binding import
- GNU Radio Companion block definition

### Check the Python binding

```bash
python3 -c "import htra_source; print(htra_source.__file__)"
```

### Check the HTRA API library

```bash
ldconfig -p | grep htraapi
```

Refer to the installer's `[HTRA] Selected library:` and `[HTRA] Library source:` messages to identify the library selected during installation.

## GNU Radio usage

Start GNU Radio Companion:

```bash
gnuradio-companion
```

Search for `HTRA` in the block library and add:

```text
HTRA: IQ Source
```

Use this block as the IQ source in the GNU Radio flowgraph.

## GNU Radio examples

The package includes the following examples:

| Example | Description | Directory |
| --- | --- | --- |
| WLAN / IEEE 802.11 | WLAN demodulation example | `Examples/WLAN/` |
| ADS-B | ADS-B reception and demodulation example | `Examples/ADS-B/` |

The examples require additional GNU Radio OOT modules. Install the main `gr-htra` module before installing the corresponding example dependencies.

> The supplied WLAN and ADS-B flowgraphs may contain a `Soapy Custom Source`. To use the native HTRA OOT module, replace or reconfigure the source as `HTRA: IQ Source` and adjust the sample-rate chain as required.

## WLAN extension

The WLAN example requires `gr-foo`, `gr-ieee802-11`, and related GNU Radio/Python dependencies.

From the project root, run:

```bash
cd Examples/WLAN
chmod +x install_wifi.sh
sudo ./install_wifi.sh
```

After installation, open the flowgraph:

```bash
gnuradio-companion WLAN_demod.grc
```

Alternatively, run the supplied Python example:

```bash
python3 wifi_rx.py
```

## ADS-B extension

The ADS-B example requires an additional ADS-B OOT module compatible with GNU Radio 3.10.

From the project root, run:

```bash
cd Examples/ADS-B
chmod +x install_adsb.sh
./install_adsb.sh
```

Run the installer as a normal user. It requests `sudo` internally where required.

After installation, open the flowgraph:

```bash
gnuradio-companion ADSB_demod.grc
```

Alternatively, run the supplied Python example:

```bash
python3 adsb_rx.py
```

## Uninstallation

From the project root, run:

```bash
chmod +x uninstall.sh
./uninstall.sh
```

The uninstaller removes the GNU Radio HTRA module while retaining the HTRA API and runtime libraries, regardless of whether they were provided by the system or installed from the bundled SDK. This avoids removing libraries that may be required by other HTRA applications.

## Troubleshooting

### CMake cannot find GNU Radio

Check the installed GNU Radio version:

```bash
gnuradio-config-info --version
```

If `GnuradioConfig.cmake` is missing, install the GNU Radio development package for the Linux distribution.

### An existing HTRA API is not selected

Check the host and library architectures:

```bash
uname -m
file -L /path/to/libhtraapi.so.0.x.y
```

The ELF architecture of the library must match the host CPU architecture.

### The HTRA API library cannot be loaded

Check the registered HTRA API libraries and the dependencies of the selected library:

```bash
ldconfig -p | grep htraapi
ldd /path/to/libhtraapi.so.0.x.y | grep 'not found'
```

If a local or device-provided HTRA API is selected, repair its missing dependencies rather than deleting it merely to force the bundled fallback.

### The HTRA source block is not listed

Run the installation verification script and check that the Python binding can be imported:

```bash
./verify_install.sh
python3 -c "import htra_source; print(htra_source.__file__)"
```

Restart GNU Radio Companion after installation and search for `HTRA: IQ Source` again.

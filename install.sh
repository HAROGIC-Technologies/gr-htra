#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${PROJECT_ROOT}/build"
INSTALL_PREFIX="${HTRA_INSTALL_PREFIX:-/usr/local}"

log()  { printf '\n[HTRA] %s\n' "$*" >&2; }
warn() { printf '\n[HTRA] WARNING: %s\n' "$*" >&2; }
fail() { printf '\n[HTRA] ERROR: %s\n' "$*" >&2; exit 1; }

command -v uname >/dev/null 2>&1 || fail "uname is unavailable."
ARCH="$(uname -m)"
case "${ARCH}" in
    aarch64|arm64)
        ARCH_KEY="aarch64"
        ARCH_DESCRIPTION="ARM64/aarch64"
        ARCH_PATTERN='ARM aarch64'
        ;;
    armv7l|armv7|armhf)
        ARCH_KEY="armv7"
        ARCH_DESCRIPTION="ARMv7/armhf"
        ARCH_PATTERN='ELF 32-bit.*ARM'
        ;;
    x86_64|amd64)
        ARCH_KEY="x86_64"
        ARCH_DESCRIPTION="x86_64"
        ARCH_PATTERN='x86-64'
        ;;
    *)
        fail "Unsupported architecture: ${ARCH}. Supported: aarch64/arm64, armv7/armv7l/armhf, x86_64/amd64."
        ;;
esac

BUNDLED_LIB_DIR="${PROJECT_ROOT}/htraapi/lib/${ARCH_KEY}"

for cmd in cmake file ldconfig; do
    command -v "${cmd}" >/dev/null 2>&1 || fail "Missing command: ${cmd}"
done
command -v sudo >/dev/null 2>&1 || fail "sudo is required."
sudo -v

is_compatible_library() {
    local candidate="$1"
    [[ -e "${candidate}" || -L "${candidate}" ]] || return 1
    file -L "${candidate}" 2>/dev/null | grep -Eq "${ARCH_PATTERN}"
}

find_local_htraapi() {
    local candidate real
    local -A seen=()
    local -a candidates=()

    # First preference: libraries known to the dynamic linker.
    while IFS= read -r candidate; do
        [[ -n "${candidate}" ]] && candidates+=("${candidate}")
    done < <(ldconfig -p 2>/dev/null | awk '/libhtraapi\.so/{print $NF}')

    # Also detect versioned libraries that may exist before ldconfig or without
    # an unversioned development symlink.
    while IFS= read -r candidate; do
        [[ -n "${candidate}" ]] && candidates+=("${candidate}")
    done < <(find /usr/local/lib /usr/lib /lib \
        -maxdepth 4 \( -type f -o -type l \) -name 'libhtraapi.so*' \
        -print 2>/dev/null | sort -V)

    for candidate in "${candidates[@]}"; do
        [[ -n "${candidate}" ]] || continue
        real="$(readlink -f "${candidate}" 2>/dev/null || true)"
        [[ -n "${real}" ]] || continue
        [[ -z "${seen[${real}]+x}" ]] || continue
        seen["${real}"]=1

        if is_compatible_library "${real}"; then
            printf '%s\n' "${real}"
            return 0
        fi
    done
    return 1
}

validate_bundled_directory() {
    local f
    [[ -d "${BUNDLED_LIB_DIR}" ]] || \
        fail "Bundled library directory is missing: ${BUNDLED_LIB_DIR}"

    find "${BUNDLED_LIB_DIR}" -maxdepth 1 -type f -name 'libhtraapi.so.*' | grep -q . || \
        fail "No bundled libhtraapi.so.* found in ${BUNDLED_LIB_DIR}"

    while IFS= read -r f; do
        if ! is_compatible_library "${f}"; then
            fail "Bundled library has the wrong architecture: ${f}\n$(file -L "${f}" 2>/dev/null || true)"
        fi
    done < <(find "${BUNDLED_LIB_DIR}" -maxdepth 1 -type f -name '*.so*' -print)
}

install_bundled_stack() {
    local f base htra_file=""

    validate_bundled_directory
    sudo mkdir -p "${INSTALL_PREFIX}/lib"
    log "No compatible local libhtraapi was found."
    log "Installing bundled ${ARCH_DESCRIPTION} libraries from ${BUNDLED_LIB_DIR}"

    while IFS= read -r f; do
        base="$(basename "${f}")"
        sudo install -m 0755 "${f}" "${INSTALL_PREFIX}/lib/${base}"
        case "${base}" in
            libhtraapi.so.*)
                htra_file="${INSTALL_PREFIX}/lib/${base}"
                sudo ln -sfn "${base}" "${INSTALL_PREFIX}/lib/libhtraapi.so.0"
                sudo ln -sfn "libhtraapi.so.0" "${INSTALL_PREFIX}/lib/libhtraapi.so"
                ;;
            libusb-1.0.so.0.*)
                sudo ln -sfn "${base}" "${INSTALL_PREFIX}/lib/libusb-1.0.so.0"
                ;;
            libgomp.so.1.*)
                sudo ln -sfn "${base}" "${INSTALL_PREFIX}/lib/libgomp.so.1"
                ;;
        esac
    done < <(find "${BUNDLED_LIB_DIR}" -maxdepth 1 -type f -name '*.so*' -print | sort)

    sudo ldconfig
    [[ -n "${htra_file}" ]] || fail "Bundled HTRA API installation did not produce a libhtraapi file."
    printf '%s\n' "${htra_file}"
}

log "Host architecture: ${ARCH_DESCRIPTION} (${ARCH})"
log "Searching for an existing local HTRA API library first"
HTRAAPI_PATH=""
HTRAAPI_SOURCE="local"
if HTRAAPI_PATH="$(find_local_htraapi)"; then
    log "Using existing local HTRA API: ${HTRAAPI_PATH}"
else
    HTRAAPI_SOURCE="bundled"
    HTRAAPI_PATH="$(install_bundled_stack)"
fi

HTRAAPI_REAL="$(readlink -f "${HTRAAPI_PATH}")"
HTRAAPI_INFO="$(file -L "${HTRAAPI_REAL}")"
printf '[HTRA] Selected library: %s\n' "${HTRAAPI_REAL}"
printf '[HTRA] Library source:   %s\n' "${HTRAAPI_SOURCE}"
printf '[HTRA] Library format:   %s\n' "${HTRAAPI_INFO}"
printf '%s' "${HTRAAPI_INFO}" | grep -Eq "${ARCH_PATTERN}" || \
    fail "The selected libhtraapi is incompatible with ${ARCH_DESCRIPTION}."

if command -v ldd >/dev/null 2>&1; then
    MISSING_DEPS="$(ldd "${HTRAAPI_REAL}" 2>/dev/null | awk '/not found/{print $1}' | xargs || true)"
    [[ -z "${MISSING_DEPS}" ]] || \
        fail "Missing HTRA API runtime dependencies: ${MISSING_DEPS}"
fi

log "Installing HTRA headers and device configuration files"
sudo mkdir -p "${INSTALL_PREFIX}/include"
sudo install -m 0644 "${PROJECT_ROOT}/htraapi/include/htra_api.h" "${INSTALL_PREFIX}/include/htra_api.h"
if [[ -f "${PROJECT_ROOT}/htraapi/include/htra_api_pnm.h" ]]; then
    sudo install -m 0644 "${PROJECT_ROOT}/htraapi/include/htra_api_pnm.h" "${INSTALL_PREFIX}/include/htra_api_pnm.h"
fi
sudo install -m 0644 "${PROJECT_ROOT}/htraapi/configs/htrausb.conf" /etc/htrausb.conf
sudo install -m 0644 "${PROJECT_ROOT}/htraapi/configs/htra-cyusb.rules" /etc/udev/rules.d/htra-cyusb.rules
if command -v udevadm >/dev/null 2>&1; then
    sudo udevadm control --reload-rules || true
    sudo udevadm trigger || true
fi

log "Configuring the GNU Radio module"
rm -rf "${BUILD_DIR}"
cmake -S "${PROJECT_ROOT}" -B "${BUILD_DIR}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="${INSTALL_PREFIX}" \
    -DHTRAAPI_LIBRARY="${HTRAAPI_REAL}" \
    -DHTRAAPI_INCLUDE_DIR="${PROJECT_ROOT}/htraapi/include" \
    -DENABLE_PYTHON=ON

log "Building"
cmake --build "${BUILD_DIR}" --parallel "$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"

log "Installing the GNU Radio module"
sudo cmake --install "${BUILD_DIR}"
sudo ldconfig

log "Installation completed"
printf '%s\n' "HTRA API source: ${HTRAAPI_SOURCE}"
printf '%s\n' "HTRA API library: ${HTRAAPI_REAL}"
printf '%s\n' "Run ./verify_install.sh to verify the library, Python binding, and GRC block."
printf '%s\n' "Copy device calibration .txt files into CalFile/, then run ./CopyCalFile.sh."

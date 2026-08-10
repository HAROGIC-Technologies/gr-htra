#!/usr/bin/env bash
set -u

PASS=0
FAIL=0
pass() { printf '[PASS] %s\n' "$*"; PASS=$((PASS + 1)); }
fail() { printf '[FAIL] %s\n' "$*"; FAIL=$((FAIL + 1)); }

ARCH="$(uname -m)"
case "${ARCH}" in
    aarch64|arm64)
        ARCH_PATTERN='ARM aarch64'
        ARCH_DESCRIPTION='ARM64/aarch64'
        ;;
    armv7l|armv7|armhf)
        ARCH_PATTERN='ELF 32-bit.*ARM'
        ARCH_DESCRIPTION='ARMv7/armhf'
        ;;
    x86_64|amd64)
        ARCH_PATTERN='x86-64'
        ARCH_DESCRIPTION='x86_64'
        ;;
    *)
        ARCH_PATTERN='a^'
        ARCH_DESCRIPTION="unsupported (${ARCH})"
        ;;
esac

if [[ "${ARCH_DESCRIPTION}" == unsupported* ]]; then
    fail "System architecture is ${ARCH}"
else
    pass "System architecture is ${ARCH_DESCRIPTION} (${ARCH})"
fi

HTRA_LIB=""
while IFS= read -r candidate; do
    if [[ -e "${candidate}" || -L "${candidate}" ]] && \
       file -L "${candidate}" 2>/dev/null | grep -Eq "${ARCH_PATTERN}"; then
        HTRA_LIB="$(readlink -f "${candidate}")"
        break
    fi
done < <(ldconfig -p 2>/dev/null | awk '/libhtraapi\.so/{print $NF}')

if [[ -z "${HTRA_LIB}" ]]; then
    while IFS= read -r candidate; do
        if file -L "${candidate}" 2>/dev/null | grep -Eq "${ARCH_PATTERN}"; then
            HTRA_LIB="$(readlink -f "${candidate}")"
            break
        fi
    done < <(find /usr/local/lib /usr/lib /lib -maxdepth 4 \
        \( -type f -o -type l \) -name 'libhtraapi.so*' -print 2>/dev/null | sort -V)
fi

if [[ -n "${HTRA_LIB}" && -e "${HTRA_LIB}" ]]; then
    INFO="$(file -L "${HTRA_LIB}")"
    if printf '%s' "${INFO}" | grep -Eq "${ARCH_PATTERN}"; then
        pass "HTRA API architecture is correct: ${HTRA_LIB}"
    else
        fail "HTRA API architecture is incompatible: ${INFO}"
    fi
    if command -v ldd >/dev/null 2>&1; then
        MISSING_DEPS="$(ldd "${HTRA_LIB}" 2>/dev/null | awk '/not found/{print $1}' | xargs || true)"
        if [[ -z "${MISSING_DEPS}" ]]; then
            pass "HTRA API runtime dependencies are available"
        else
            fail "Missing HTRA API runtime dependencies: ${MISSING_DEPS}"
        fi
    fi
else
    fail "A compatible libhtraapi was not found"
fi

MODULE_LIB="$(find /usr/local/lib /usr/lib -maxdepth 4 -type f \
    \( -name 'libgnuradio-htra_device.so*' -o -name 'libgnuradio-htra_device.a' \) \
    2>/dev/null | head -n 1)"
if [[ -n "${MODULE_LIB}" ]]; then
    pass "GNU Radio HTRA module library found: ${MODULE_LIB}"
    if command -v nm >/dev/null 2>&1 && command -v c++filt >/dev/null 2>&1; then
        if nm -D --defined-only "${MODULE_LIB}" 2>/dev/null | c++filt | grep -q 'gr::htra_device::htra_source::make'; then
            pass "htra_source::make is exported by the GNU Radio module"
        else
            fail "htra_source::make is not exported"
        fi
    fi
else
    fail "GNU Radio HTRA module library was not found"
fi

PYTHON_BIN="${PYTHON_BIN:-python3}"
if "${PYTHON_BIN}" -c 'import htra_source; print(htra_source.__file__)' >/tmp/htra_python_path.txt 2>/tmp/htra_python_error.txt; then
    pass "Python binding imports: $(cat /tmp/htra_python_path.txt)"
else
    fail "Python binding import failed: $(tr '\n' ' ' </tmp/htra_python_error.txt)"
fi
rm -f /tmp/htra_python_path.txt /tmp/htra_python_error.txt

GRC_FILE="$(find /usr/local/share /usr/share -type f -name 'htra_device_htra_source.block.yml' 2>/dev/null | head -n 1)"
if [[ -n "${GRC_FILE}" ]]; then
    pass "GRC block found: ${GRC_FILE}"
else
    fail "GRC block definition was not found"
fi

printf '\nVerification result: %d passed, %d failed.\n' "${PASS}" "${FAIL}"
[[ ${FAIL} -eq 0 ]]

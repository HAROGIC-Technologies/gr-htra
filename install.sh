#!/usr/bin/env bash
set -Eeuo pipefail
export LC_ALL=C

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${PROJECT_ROOT}/build"
INSTALL_PREFIX="${HTRA_INSTALL_PREFIX:-/usr/local}"
SDK_ROOT=/opt/gr-htra
SDK_MARKER=.gr-htra-sdk-owner
SDK_OWNER=gr-htra-receiver-sdk-v1

log()  { printf '\n[HTRA] %s\n' "$*" >&2; }
fail() { printf '\n[HTRA] ERROR: %s\n' "$*" >&2; exit 1; }

case "$(uname -m)" in
    aarch64|arm64) ARCH_KEY=aarch64; ARCH_PATTERN='ARM aarch64' ;;
    armv7l|armv7|armhf) ARCH_KEY=armv7; ARCH_PATTERN='ELF 32-bit.*ARM' ;;
    x86_64|amd64) ARCH_KEY=x86_64; ARCH_PATTERN='x86-64' ;;
    *) fail "Unsupported architecture: $(uname -m)" ;;
esac
BUNDLED_LIB_DIR="${PROJECT_ROOT}/htraapi/lib/${ARCH_KEY}"
for cmd in cmake file readelf ldd sha256sum ldconfig sudo; do
    command -v "$cmd" >/dev/null 2>&1 || fail "Missing command: $cmd"
done
sudo -v
[[ "$INSTALL_PREFIX" = /* ]] || fail "HTRA_INSTALL_PREFIX must be an absolute path."

# Never replace an unrelated directory or follow a symlink under /opt.
check_sdk_owner() {
    if [[ -e "$SDK_ROOT" || -L "$SDK_ROOT" ]]; then
        [[ -d "$SDK_ROOT" && ! -L "$SDK_ROOT" && -f "$SDK_ROOT/$SDK_MARKER" && ! -L "$SDK_ROOT/$SDK_MARKER" ]] || \
            fail "$SDK_ROOT already exists but is not owned by this installer."
        [[ "$(cat "$SDK_ROOT/$SDK_MARKER")" == "$SDK_OWNER" ]] || fail "Invalid SDK ownership marker."
        if [[ -f "$SDK_ROOT/install-prefix.txt" ]]; then
            [[ "$(cat "$SDK_ROOT/install-prefix.txt")" == "$INSTALL_PREFIX" ]] || \
                fail "Install prefix changed. Run the new uninstall.sh first."
        fi
    fi
}
check_sdk_owner

# Build from a fresh staging directory, not from any system SDK.
log "Preparing bundled HTRA API (${ARCH_KEY})"
rm -rf "$BUILD_DIR"
STAGED_SDK="$BUILD_DIR/sdk"
mkdir -p "$STAGED_SDK/lib" "$STAGED_SDK/include"
shopt -s nullglob
libs=("$BUNDLED_LIB_DIR"/*.so*)
core=("$BUNDLED_LIB_DIR"/libhtraapi.so.[0-9]* )
[[ ${#core[@]} -eq 1 && -f "${core[0]}" ]] || fail "Expected exactly one versioned HTRA API file in $BUNDLED_LIB_DIR"
[[ -f "$PROJECT_ROOT/htraapi/include/htra_api.h" ]] || fail "Bundled HTRA API header is missing."
for f in "${libs[@]}"; do
    [[ -f "$f" && ! -L "$f" ]] || fail "Unexpected bundled library: $f"
    file -L "$f" | grep -Eq "$ARCH_PATTERN" || fail "Wrong ELF architecture: $f"
    install -m 0755 "$f" "$STAGED_SDK/lib/$(basename "$f")"
    soname="$(readelf -d "$f" | sed -n 's/.*(SONAME).*\[\(.*\)\].*/\1/p')"
    if [[ -n "$soname" && "$soname" != "$(basename "$f")" ]]; then
        [[ "$soname" != */* ]] || fail "Invalid SONAME: $soname"
        ln -s "$(basename "$f")" "$STAGED_SDK/lib/$soname"
    fi
done
ln -s libhtraapi.so.0 "$STAGED_SDK/lib/libhtraapi.so"
install -m 0644 "$PROJECT_ROOT"/htraapi/include/*.h "$STAGED_SDK/include/"
printf '%s\n' "$SDK_OWNER" > "$STAGED_SDK/$SDK_MARKER"
printf '%s\n' "$INSTALL_PREFIX" > "$STAGED_SDK/install-prefix.txt"
(cd "$STAGED_SDK" && sha256sum lib/*.so* include/*.h > sdk.sha256)

# Inspect the exact bundled SDK with no user LD_LIBRARY_PATH/LD_PRELOAD override.
for f in "$STAGED_SDK"/lib/*.so*; do
    [[ ! -L "$f" ]] || continue
    deps="$(env -u LD_LIBRARY_PATH -u LD_PRELOAD ldd "$f")" || fail "Cannot inspect dependencies: $f"
    if grep -q 'not found' <<< "$deps"; then
        printf '%s\n' "$deps" >&2
        fail "Missing runtime dependencies for $(basename "$f")"
    fi
done
log "Configuring and building with bundled headers and libraries"
cmake -S "$PROJECT_ROOT" -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$INSTALL_PREFIX" \
    -DHTRAAPI_BUILD_ROOT="$STAGED_SDK" \
    -DENABLE_PYTHON=ON
cmake --build "$BUILD_DIR" --parallel "$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)"

# Replace only the installer-owned SDK directory, after a successful build.
# A full directory replacement also removes files from previous SDK versions.
check_sdk_owner
sudo mkdir -p /opt
NEW_SDK="$(sudo mktemp -d /opt/.gr-htra-new.XXXXXXXX)"
OLD_SDK=""
cleanup() {
    if [[ -n "$NEW_SDK" ]]; then sudo rm -rf -- "$NEW_SDK"; fi
    if [[ -n "$OLD_SDK" ]]; then
        if [[ ! -e "$SDK_ROOT" ]]; then
            sudo mv -T -- "$OLD_SDK" "$SDK_ROOT"
        else
            printf '[HTRA] Previous SDK retained at %s after incomplete installation.\n' "$OLD_SDK" >&2
        fi
    fi
}
trap cleanup EXIT
sudo cp -a "$STAGED_SDK/." "$NEW_SDK/"
sudo chown -R root:root "$NEW_SDK"
sudo chmod 0755 "$NEW_SDK"
if [[ -d "$SDK_ROOT" ]]; then
    OLD_SDK="$(sudo mktemp -d /opt/.gr-htra-old.XXXXXXXX)"
    sudo rmdir "$OLD_SDK"
    sudo mv -T -- "$SDK_ROOT" "$OLD_SDK"
fi
sudo mv -T -- "$NEW_SDK" "$SDK_ROOT"
NEW_SDK=""

# Existing device configuration files are shared with other applications.
# Install them only when missing, and never remove them during uninstallation.
for config in htrausb.conf htra-cyusb.rules; do
    case "$config" in
        htrausb.conf) dest=/etc/htrausb.conf ;;
        *) dest=/etc/udev/rules.d/htra-cyusb.rules ;;
    esac
    if [[ ! -e "$dest" && ! -L "$dest" ]]; then
        sudo install -d -m 0755 "$(dirname "$dest")"
        sudo install -m 0644 "$PROJECT_ROOT/htraapi/configs/$config" "$dest"
        if [[ "$config" == htra-cyusb.rules ]] && command -v udevadm >/dev/null 2>&1; then
            sudo udevadm control --reload-rules || true
            sudo udevadm trigger --subsystem-match=usb || true
        fi
    fi
done

log "Installing the GNU Radio module"
# Preserve the old manifest until the new module installation has succeeded.
if [[ -n "$OLD_SDK" && -f "$OLD_SDK/module-install-manifest.txt" ]]; then
    sudo install -m 0644 "$OLD_SDK/module-install-manifest.txt" "$SDK_ROOT/module-install-manifest.txt"
fi
sudo cmake --install "$BUILD_DIR"
sudo install -m 0644 "$BUILD_DIR/install_manifest.txt" "$SDK_ROOT/current-install-manifest.txt"
# Retain previous managed paths as well, so changed Python install paths can
# still be removed by uninstall.sh. No system SDK paths are recorded here.
{
    if [[ -f "$SDK_ROOT/module-install-manifest.txt" ]]; then cat "$SDK_ROOT/module-install-manifest.txt"; fi
    cat "$BUILD_DIR/install_manifest.txt"
} | sort -u > "$BUILD_DIR/module-install-manifest.txt"
sudo install -m 0644 "$BUILD_DIR/module-install-manifest.txt" "$SDK_ROOT/module-install-manifest.txt"
if [[ -n "$OLD_SDK" ]]; then sudo rm -rf -- "$OLD_SDK"; OLD_SDK=""; fi
# Refresh only the ordinary GNU Radio module cache; do not register SDK_ROOT/lib.
sudo ldconfig -X
log "Installation completed. Verifying the installed SDK and module."
if ! bash "$PROJECT_ROOT/verify_install.sh"; then
    fail "Files are installed, but verification failed. Resolve the reported conflict before using the module."
fi
printf '%s\n' "HTRA API: $SDK_ROOT/lib/$(basename "${core[0]}")" \
    "Calibration files were not modified. Use CopyCalFile.sh separately if needed."

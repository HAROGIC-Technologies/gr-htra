#!/usr/bin/env bash
set -Eeuo pipefail
export LC_ALL=C

SDK_ROOT=/opt/gr-htra
SDK_MARKER=.gr-htra-sdk-owner
MANIFEST="$SDK_ROOT/module-install-manifest.txt"
fail() { printf '[HTRA] ERROR: %s\n' "$*" >&2; exit 1; }

# Only remove files installed by this version of the OOT installer.
if [[ ! -e "$SDK_ROOT" && ! -L "$SDK_ROOT" ]]; then
    printf '[HTRA] No private SDK installation found. Nothing removed.\n'
    exit 0
fi
[[ -d "$SDK_ROOT" && ! -L "$SDK_ROOT" && -f "$SDK_ROOT/$SDK_MARKER" && ! -L "$SDK_ROOT/$SDK_MARKER" ]] || \
    fail "$SDK_ROOT is not owned by this installer. Nothing removed."
[[ "$(cat "$SDK_ROOT/$SDK_MARKER")" == gr-htra-receiver-sdk-v1 ]] || fail "Invalid SDK ownership marker."
[[ -f "$MANIFEST" && ! -L "$MANIFEST" ]] || fail "Installation manifest missing. Refusing to guess which module files to delete."

# Validate the complete manifest before removing any files.
mapfile -t paths < "$MANIFEST"
[[ ${#paths[@]} -gt 0 ]] || fail "Empty module manifest."
for path in "${paths[@]}"; do
    [[ "$path" = /* && "$path" != *'/../'* && "$path" != *'/./'* ]] || fail "Unsafe manifest path: $path"
    case "$path" in
        */lib/libgnuradio-htra_device.so|*/lib/libgnuradio-htra_device.so.*|\
        */include/htra_device/api.h|*/include/htra_device/htra_source.h|\
        */htra_source.cpython-*.so|*/htra_source.so|\
        */share/gnuradio/grc/blocks/htra_device_htra_source.block.yml) ;;
        *) fail "Unexpected module manifest entry: $path" ;;
    esac
done
sudo -v
for path in "${paths[@]}"; do
    sudo rm -f -- "$path"
    case "$path" in */include/htra_device/*) sudo rmdir -- "$(dirname "$path")" 2>/dev/null || true ;; esac
done
sudo rm -rf -- "$SDK_ROOT"
sudo ldconfig -X
printf '%s\n' '[HTRA] GNU Radio module and private SDK removed.' \
    '[HTRA] System SDKs, USB configuration and calibration files retained.'

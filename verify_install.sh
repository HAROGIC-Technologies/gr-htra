#!/usr/bin/env bash
set -Eeuo pipefail
export LC_ALL=C

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK_ROOT=/opt/gr-htra
SDK_LIB="$SDK_ROOT/lib"
MANIFEST="$SDK_ROOT/current-install-manifest.txt"
fail() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }
pass() { printf '[PASS] %s\n' "$*"; }

case "$(uname -m)" in
    aarch64|arm64) ARCH_KEY=aarch64; ARCH_PATTERN='ARM aarch64' ;;
    armv7l|armv7|armhf) ARCH_KEY=armv7; ARCH_PATTERN='ELF 32-bit.*ARM' ;;
    x86_64|amd64) ARCH_KEY=x86_64; ARCH_PATTERN='x86-64' ;;
    *) fail "Unsupported architecture: $(uname -m)" ;;
esac
[[ -f "$SDK_ROOT/.gr-htra-sdk-owner" && "$(cat "$SDK_ROOT/.gr-htra-sdk-owner")" == gr-htra-receiver-sdk-v1 ]] || fail "Private SDK not installed."
[[ -f "$MANIFEST" ]] || fail "Current module manifest not found."
HTRA_LIB="$(readlink -f "$SDK_LIB/libhtraapi.so.0")"
[[ -f "$HTRA_LIB" && "$(dirname "$HTRA_LIB")" == "$SDK_LIB" ]] || fail "HTRA API is not in the private SDK."
file -L "$HTRA_LIB" | grep -Eq "$ARCH_PATTERN" || fail "Wrong HTRA API architecture."
pass "HTRA API: $HTRA_LIB ($ARCH_KEY)"
(cd "$SDK_ROOT" && sha256sum --quiet -c sdk.sha256) || fail "Private SDK checksum mismatch."
shopt -s nullglob
for src in "$PROJECT_ROOT/htraapi/lib/$ARCH_KEY"/*.so*; do
    cmp -s "$src" "$SDK_LIB/$(basename "$src")" || fail "Installed library differs from bundled file: $(basename "$src")"
done
for src in "$PROJECT_ROOT/htraapi/include"/*.h; do
    cmp -s "$src" "$SDK_ROOT/include/$(basename "$src")" || fail "Installed header differs from bundled file: $(basename "$src")"
done
pass "Installed SDK matches this package byte for byte"

# Inspect the current module rather than searching for old system copies.
MODULE_LIB=""
GRC_FILE=""
while IFS= read -r path; do
    case "$path" in
        */libgnuradio-htra_device.so) MODULE_LIB="$path" ;;
        */htra_device_htra_source.block.yml) GRC_FILE="$path" ;;
    esac
done < "$MANIFEST"
[[ -f "$MODULE_LIB" ]] || fail "Installed GNU Radio module not found."
[[ -f "$GRC_FILE" ]] || fail "Installed GRC block not found."
pass "Module: $MODULE_LIB"
pass "GRC block: $GRC_FILE"
DEPS="$(ldd "$MODULE_LIB")" || fail "Unable to inspect the module dependencies."
if grep -q 'not found' <<< "$DEPS"; then printf '%s\n' "$DEPS"; fail "Missing module dependencies."; fi
RESOLVED="$(awk '$1 == "libhtraapi.so.0" && $2 == "=>" {print $3}' <<< "$DEPS")"
[[ -n "$RESOLVED" && "$(readlink -f "$RESOLVED")" == "$HTRA_LIB" ]] || \
    fail "Module resolves HTRA API to '${RESOLVED:-unknown}', expected $HTRA_LIB"
pass "ELF dependency resolves to private HTRA API"

# In a real Python process, verify the imported binding and the loaded SDK.
# Import only; no device open or calibration access is required.
"${PYTHON_BIN:-python3}" - "$MANIFEST" "$HTRA_LIB" "$MODULE_LIB" <<'PY'
import os
import sys
from pathlib import Path
from gnuradio import gr
import htra_source

manifest, expected_sdk, expected_module = sys.argv[1:]
expected_sdk = os.path.realpath(expected_sdk)
expected_module = os.path.realpath(expected_module)
allowed = {os.path.realpath(p) for p in Path(manifest).read_text().splitlines()}
binding = os.path.realpath(htra_source.__file__)
if binding not in allowed:
    sys.exit(f"[FAIL] Python imported an old or unrelated binding: {binding}")
loaded = set()
with open('/proc/self/maps') as maps:
    for line in maps:
        fields = line.rstrip('\n').split(maxsplit=5)
        if len(fields) != 6 or not fields[5].startswith('/'):
            continue
        loaded.add(fields[5])
sdk_maps = {os.path.realpath(p) for p in loaded if os.path.basename(p).startswith('libhtraapi.so')}
module_maps = {os.path.realpath(p) for p in loaded if os.path.basename(p).startswith('libgnuradio-htra_device.so')}
if sdk_maps != {expected_sdk}:
    sys.exit(f"[FAIL] Actual HTRA API mappings: {sorted(sdk_maps)}; expected {expected_sdk}")
if module_maps != {expected_module}:
    sys.exit(f"[FAIL] Actual OOT mappings: {sorted(module_maps)}; expected {expected_module}")
print(f"[PASS] Python binding: {binding}")
print(f"[PASS] Actually loaded HTRA API: {expected_sdk}")
PY
printf '%s\n' '[PASS] Verification completed (no hardware acquisition test).'

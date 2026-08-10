#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="${PROJECT_ROOT}/CalFile"
DST_DIR="/bin/CalFile"

shopt -s nullglob
FILES=("${SRC_DIR}"/*.txt)
if (( ${#FILES[@]} == 0 )); then
    printf 'No calibration .txt files were found in %s\n' "${SRC_DIR}" >&2
    exit 1
fi

sudo install -d -m 0755 "${DST_DIR}"
for file in "${FILES[@]}"; do
    sudo install -m 0644 "${file}" "${DST_DIR}/$(basename "${file}")"
done

printf 'Installed %d calibration file(s) into %s\n' "${#FILES[@]}" "${DST_DIR}"

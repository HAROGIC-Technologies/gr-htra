#!/usr/bin/env bash
set -Eeuo pipefail

printf '%s\n' "Uninstalling only the gr-htra GNU Radio module."
printf '%s\n' "HTRA API/runtime libraries are NOT removed, whether device-provided or installed from htraapi/lib/."

sudo rm -f /usr/local/lib/libgnuradio-htra_device.so*
sudo rm -rf /usr/local/include/htra_device
sudo find /usr/local/lib /usr/lib -type f -name 'htra_source.cpython-*.so' -delete 2>/dev/null || true
sudo rm -f /usr/local/share/gnuradio/grc/blocks/htra_device_htra_source.block.yml
sudo rm -f /usr/share/gnuradio/grc/blocks/htra_device_htra_source.block.yml
sudo ldconfig

printf '%s\n' "gr-htra module removed."
printf '%s\n' "Support files retained: HTRA API libraries, /usr/local/include/htra_api*.h, /etc/htrausb.conf, and the udev rule."

#!/bin/sh
# Initramfs hook to setup vendor firmware from ESP for Apple Silicon Macs
# Extracts firmware.cpio from ESP to /vendorfw in initramfs
# Also see: https://asahilinux.org/docs/platform/open-os-interop/#os-handling

set -e

DT_ESP_FILE="/proc/device-tree/chosen/asahi,efi-system-partition"

# Check if we're on Apple Silicon Mac
if [ ! -f "$DT_ESP_FILE" ]; then
	echo "Error: Not on Apple Silicon Mac or missing device tree property" >&2
	exit 1
fi

# Read ESP PARTUUID as string
ESP_PARTUUID=$(cat "$DT_ESP_FILE")

if [ -z "$ESP_PARTUUID" ]; then
	echo "Error: Failed to read ESP PARTUUID from device tree" >&2
	exit 1
fi

echo "Found ESP PARTUUID: $ESP_PARTUUID"

# Find the ESP's block device. udev may not be running yet (e.g. when starting
# on Duranium), so retry blkid until the NVMe device has
# appeared, up to ~5s
ESP_DEVICE=""
for _ in $(seq 50); do
	ESP_DEVICE=$(blkid -t PARTUUID="$ESP_PARTUUID" -o device) && break
	sleep 0.1
done

if [ ! -b "$ESP_DEVICE" ]; then
	echo "Error: ESP device not found for PARTUUID $ESP_PARTUUID" >&2
	exit 1
fi

echo "Found ESP device: $ESP_DEVICE"

# Mount ESP
if ! mount -t vfat "$ESP_DEVICE" /boot; then
	echo "Error: Failed to mount ESP" >&2
	exit 1
fi
echo "Mounted ESP to /boot"

cleanup() {
	if mountpoint -q /boot 2>/dev/null; then
		umount /boot || echo "Warning: Failed to unmount ESP" >&2
	fi
}
trap cleanup EXIT

# Check if firmware.cpio exists
if [ ! -f "/boot/vendorfw/firmware.cpio" ]; then
	umount /boot
	echo "Error: Firmware CPIO not found: /boot/vendorfw/firmware.cpio" >&2
	exit 1
fi

# Check for existing content and warn
if [ -n "$(ls -A /vendorfw 2>/dev/null)" ]; then
	echo "Warning: /vendorfw already contains files, overwriting..." >&2
fi

# Extract firmware CPIO
echo "Extracting vendor firmware..."
cd /
if ! cpio -dui -F "/boot/vendorfw/firmware.cpio"; then
	echo "Error: Failed to extract firmware CPIO" >&2
	exit 1
fi

# Duranium ships this symlink in its initramfs, since /usr is read-only there
if [ ! -L /usr/lib/firmware/vendor ]; then
	mkdir -p /usr/lib/firmware
	ln -s /vendorfw /usr/lib/firmware/vendor
fi

echo "Vendor firmware setup complete"

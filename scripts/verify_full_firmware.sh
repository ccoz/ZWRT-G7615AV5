#!/usr/bin/env bash
# Verify a built G7615AV5 WAN-edition sysupgrade image (USB NIC drivers, MaoFan theme,
# default LAN IP 192.168.10.1, NPU usb_wan_egress=direct, BootWeb unified-UBI support,
# rootfs permissions, manifest entries, and optional sha256sums).
#
# Usage:
#   bash scripts/verify_full_firmware.sh <sysupgrade.bin> <manifest> [sha256sums]
set -euo pipefail

IMG="${1:?Usage: $0 <sysupgrade.bin> <manifest> [sha256sums]}"
MANIFEST="${2:?Usage: $0 <sysupgrade.bin> <manifest> [sha256sums]}"
SHAFILE="${3:-}"

[ -f "$IMG" ] || { echo "[ERROR] Image not found: $IMG" >&2; exit 1; }
[ -f "$MANIFEST" ] || { echo "[ERROR] Manifest not found: $MANIFEST" >&2; exit 1; }
command -v unsquashfs >/dev/null 2>&1 || { echo "[ERROR] unsquashfs is required (install squashfs-tools)" >&2; exit 1; }

if [ -n "$SHAFILE" ]; then
  [ -f "$SHAFILE" ] || { echo "[ERROR] sha256sums file not found: $SHAFILE" >&2; exit 1; }
  echo "[*] Verifying SHA-256 checksums ($SHAFILE)..."
  (cd "$(dirname "$SHAFILE")" && sha256sum -c "$(basename "$SHAFILE")")
fi

echo "[*] Checking manifest for required USB networking, MaoFan & core packages..."
REQUIRED_PKGS=(
  kmod-usb-net
  kmod-usb-net-rndis
  kmod-usb-net-cdc-ether
  kmod-usb-net-cdc-ncm
  kmod-usb-net-huawei-cdc-ncm
  kmod-usb-net-cdc-mbim
  kmod-usb-net-qmi-wwan
  kmod-usb-net-cdc-eem
  kmod-usb-net-cdc-subset
  kmod-usb-net-rtl8152
  kmod-usb-net-asix
  kmod-usb-net-asix-ax88179
  kmod-usb-net-aqc111
  kmod-usb-net-ipheth
  r8152-firmware
  usbmuxd
  usb-modeswitch
  kmod-usb-serial
  kmod-usb-serial-option
  kmod-usb-serial-wwan
  kmod-usb-acm
  uqmi
  luci-proto-qmi
  umbim
  luci-proto-mbim
  comgt-ncm
  luci-proto-ncm
  usbutils
  luci-theme-maofan
  luci-app-maofan
  maofan-data
  maofan-stun
  luci-base
  luci-mod-admin-full
  luci-app-firewall
  uhttpd
  default-settings-chn
  zte-core
  zte-pon-tools
  zte-wlan-caldata
)
missing_pkgs=0
for pkg in "${REQUIRED_PKGS[@]}"; do
  if ! grep -q "^${pkg} - " "$MANIFEST"; then
    echo "  [FAIL] Missing package in manifest: $pkg" >&2
    missing_pkgs=$((missing_pkgs + 1))
  fi
done
[ "$missing_pkgs" -eq 0 ] || { echo "[ERROR] $missing_pkgs required package(s) missing from manifest" >&2; exit 1; }
echo "  [+] All ${#REQUIRED_PKGS[@]} required manifest packages present"

echo "[*] Checking manifest to ensure removed themes & apps are absent..."
FORBIDDEN_PKGS=(
  luci-theme-argon
  luci-app-argon-config
  luci-i18n-argon-config-zh-cn
  luci-theme-design
  luci-theme-bootstrap
  luci-theme-winbox
  luci-app-filetransfer
  luci-app-vsftpd
  vsftpd
  luci-app-openvpn-server
  openvpn-openssl
  openvpn-easy-rsa
  luci-app-ddns
  ddns-scripts
  ddns-scripts-services
  luci-app-vlmcsd
  vlmcsd
  luci-app-fwupdate
  luci-app-flowproxy
  luci-i18n-flowproxy-zh-cn
  luci-app-lumen
  luci-app-zte-iptv
  luci-i18n-zte-iptv-zh-cn
  zte-iptv-msd
  zte-iptv-omcproxy
  luci-proto-wireguard
  luci-app-zte-pon
  luci-i18n-zte-pon-zh-cn
  zte-fttrd
  luci-app-zte-fttr
  zmeshd
  zmeshd-ir
  zmesh-agent
  zmesh-ctl
  luci-app-zmesh
  luci-i18n-zmesh-zh-cn
  usteer
  luci-app-usteer
  luci-i18n-usteer-zh-cn
)
present_forbidden=0
for pkg in "${FORBIDDEN_PKGS[@]}"; do
  if grep -q "^${pkg} - " "$MANIFEST"; then
    echo "  [FAIL] Forbidden/removed package still present in manifest: $pkg" >&2
    present_forbidden=$((present_forbidden + 1))
  fi
done
[ "$present_forbidden" -eq 0 ] || { echo "[ERROR] $present_forbidden removed package(s) still present in manifest" >&2; exit 1; }
echo "  [+] All ${#FORBIDDEN_PKGS[@]} removed packages confirmed absent"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "[*] Inspecting sysupgrade tar & SquashFS rootfs..."
tar -tf "$IMG" | grep -q '/kernel$' || { echo "[ERROR] sysupgrade tar missing kernel" >&2; exit 1; }
tar -tf "$IMG" | grep -q '/root$' || { echo "[ERROR] sysupgrade tar missing root" >&2; exit 1; }
tar -xf "$IMG" -C "$WORK"
ROOTFS="$(find "$WORK" -name root | head -n 1)"
[ -n "$ROOTFS" ] || { echo "[ERROR] Could not locate extracted rootfs" >&2; exit 1; }

unsquashfs -ll "$ROOTFS" > "$WORK/rootfs_list.txt"

REQUIRED_KOS=(
  usbnet.ko
  rndis_host.ko
  cdc_ether.ko
  cdc_ncm.ko
  huawei_cdc_ncm.ko
  cdc_mbim.ko
  qmi_wwan.ko
  cdc_eem.ko
  cdc_subset.ko
  r8152.ko
  asix.ko
  ax88179_178a.ko
  aqc111.ko
  ipheth.ko
  cdc-acm.ko
  usbserial.ko
  usb_wwan.ko
  option.ko
)
missing_kos=0
for ko in "${REQUIRED_KOS[@]}"; do
  if ! grep -q "squashfs-root/lib/modules/[^/]*/${ko}$" "$WORK/rootfs_list.txt"; then
    echo "  [FAIL] Missing kernel module in rootfs: $ko" >&2
    missing_kos=$((missing_kos + 1))
  fi
done
[ "$missing_kos" -eq 0 ] || { echo "[ERROR] $missing_kos kernel module(s) missing from rootfs" >&2; exit 1; }
echo "  [+] All ${#REQUIRED_KOS[@]} USB network/serial .ko modules present"

REQUIRED_AUTOLOAD=(
  usb-net
  usb-net-rndis
  usb-net-cdc-ether
  usb-net-cdc-ncm
  usb-net-huawei-cdc-ncm
  usb-net-cdc-mbim
  usb-net-qmi-wwan
  usb-net-cdc-eem
  usb-net-cdc-subset
  usb-net-rtl8152
  usb-net-asix
  usb-net-asix-ax88179
  usb-net-aqc111
  usb-net-ipheth
  usb-acm
  usb-serial
  usb-serial-option
  usb-serial-wwan
)
missing_auto=0
for mod in "${REQUIRED_AUTOLOAD[@]}"; do
  if ! grep -q "squashfs-root/etc/modules\.d/${mod}$" "$WORK/rootfs_list.txt"; then
    echo "  [FAIL] Missing autoload entry: /etc/modules.d/${mod}" >&2
    missing_auto=$((missing_auto + 1))
  fi
done
[ "$missing_auto" -eq 0 ] || { echo "[ERROR] $missing_auto /etc/modules.d/ entry(ies) missing" >&2; exit 1; }
echo "  [+] All ${#REQUIRED_AUTOLOAD[@]} /etc/modules.d/* autoload entries present"

REQUIRED_FILES=(
  usr/sbin/zte-boot
  usr/libexec/zx279133-wan-ports
  sbin/usbmode
  usr/sbin/usbmuxd
  usr/bin/lsusb
  sbin/uqmi
  sbin/umbim
  lib/preinit/86_zte_wlan_caldata
  etc/modules.d/30-zte-npu
  etc/modules-boot.d/30-zte-npu
  etc/uci-defaults/30-luci-theme-maofan
  www/luci-static/maofan/cascade.css
  usr/libexec/maofan-stun
)
missing_files=0
for f in "${REQUIRED_FILES[@]}"; do
  if ! grep -q "squashfs-root/${f}\( -> .*\)\?$" "$WORK/rootfs_list.txt"; then
    echo "  [FAIL] Missing file in rootfs: /${f}" >&2
    missing_files=$((missing_files + 1))
  fi
done
[ "$missing_files" -eq 0 ] || { echo "[ERROR] $missing_files required file(s) missing from rootfs" >&2; exit 1; }
echo "  [+] All ${#REQUIRED_FILES[@]} key USB / MaoFan / BootWeb / ZTE files present"

echo "[*] Checking NPU USB WAN direct egress default in /etc/modules.d/30-zte-npu..."
npu_modline="$(unsquashfs -cat "$ROOTFS" etc/modules.d/30-zte-npu | tr -d '\r')"
if ! printf '%s\n' "$npu_modline" | grep -q 'usb_wan_egress=direct' || ! printf '%s\n' "$npu_modline" | grep -q 'vlan_offload=1'; then
  echo "[ERROR] /etc/modules.d/30-zte-npu missing expected params (got: $npu_modline)" >&2
  exit 1
fi
echo "  [+] /etc/modules.d/30-zte-npu verified: $npu_modline"

echo "[*] Checking default LAN IP (192.168.10.1), MaoFan default theme & PON TX off..."
unsquashfs -cat "$ROOTFS" bin/config_generate | grep -q '192\.168\.10\.1' || { echo "[ERROR] /bin/config_generate missing 192.168.10.1" >&2; exit 1; }
unsquashfs -cat "$ROOTFS" etc/uci-defaults/99-zte-onu-network | grep -q '192\.168\.10\.1' || { echo "[ERROR] /etc/uci-defaults/99-zte-onu-network missing 192.168.10.1" >&2; exit 1; }
unsquashfs -cat "$ROOTFS" etc/config/luci | grep -q '/luci-static/maofan' || { echo "[ERROR] /etc/config/luci not defaulting to /luci-static/maofan" >&2; exit 1; }
unsquashfs -cat "$ROOTFS" etc/config/pon | grep -q "option enabled '0'" || { echo "[ERROR] /etc/config/pon not defaulting to enabled=0" >&2; exit 1; }
echo "  [+] Default LAN IP=192.168.10.1, theme=/luci-static/maofan, PON TX=off verified"

echo "[*] Checking BootWeb unified-UBI sysupgrade support in /lib/upgrade/platform.sh..."
bootweb_hits="$(unsquashfs -cat "$ROOTFS" lib/upgrade/platform.sh | grep -c 'zte_find_ubi_vol "$(zte_find_ubi "$ubi")" kernel' || true)"
if [ "$bootweb_hits" -lt 2 ]; then
  echo "[ERROR] platform.sh missing BootWeb unified-UBI support (expected >=2 matches, got $bootweb_hits)" >&2
  exit 1
fi
echo "  [+] BootWeb unified-UBI sysupgrade support verified ($bootweb_hits hooks)"

echo "[*] Checking ROM_WORLD_WRITABLE=0..."
WORLD_W="$(awk '$1 ~ /^-.......w./ {print $0}' "$WORK/rootfs_list.txt" || true)"
if [ -n "$WORLD_W" ]; then
  echo "[ERROR] World-writable regular files found in SquashFS rootfs:" >&2
  echo "$WORLD_W" >&2
  exit 1
fi
echo "  [+] ROM_WORLD_WRITABLE=0 (PASS)"

echo "[*] Firmware release metadata:"
unsquashfs -cat "$ROOTFS" etc/openwrt_release | sed 's/^/  /'
echo "[+] WAN FIRMWARE VERIFICATION PASSED: $(basename "$IMG") ($(stat -c '%s' "$IMG") bytes)"

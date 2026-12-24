#!/usr/bin/env bash
# Build ZWRT for ZTE ZXHN G7615AV5 from source: Full edition (FTTR master, no iStore).
# Same recipe as the "Build Stage 2" step of .github/workflows/build-zwrt-g7615av5.yml.
# Only sysupgrade.bin is built; Stage 1 flashing uses the compact transit initramfs.itb.
#
# Usage (PowerShell, in the folder where you cloned this repo):
#   wsl -u root -- bash scripts/wsl_build_g7615av5_full.sh
# Root is only used to apt-install build dependencies; compiling runs as your normal WSL user.
# Results go to firmware/. Options (ZWRT_SRC, BUILD_DIR, ...): see wsl_build_common.sh.
set -euo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/wsl_build_common.sh"

build_full() {
  cd "$BUILD_DIR"

  zwrt_patch_tree
  rm -rf "$BUILD_DIR/package/luci-theme-winbox"

  echo "[*] Staging custom rootfs overlay (files/ + files-full/: tuning, Argon-only theme, FTTR master)"
  zwrt_stage_overlay files files-full
  rm -rf "$BUILD_DIR/files/www/luci-static/resources/winbox"

  echo "[*] Switching board & luci-light default theme to Argon and dropping forced luci-proto-wireguard"
  python3 - <<'PYTHEME'
from pathlib import Path

pon_mk = Path("target/linux/zte/image/pon-onus.mk")
s = pon_mk.read_text(encoding="utf-8")
s2 = s.replace("luci-theme-bootstrap luci-theme-design", "luci-theme-argon")
if s2 != s:
    pon_mk.write_text(s2, encoding="utf-8")
    print("  [+] Updated", pon_mk)

cfg_in = Path("target/linux/zte/image/Config.in")
c = cfg_in.read_text(encoding="utf-8")
c2 = "\n".join(line for line in c.splitlines() if "select PACKAGE_luci-proto-wireguard" not in line) + "\n"
if c2 != c:
    cfg_in.write_text(c2, encoding="utf-8")
    print("  [+] Removed forced luci-proto-wireguard select from", cfg_in)

zte_mk = Path("package/kernel/linux/modules/zte.mk")
z = zte_mk.read_text(encoding="utf-8")
old_mp = "MODPARAMS.npu:=vlan_offload=$(if $(CONFIG_ZTE_NPU_VLAN_OFFLOAD),1,0)"
new_mp = "MODPARAMS.npu:=vlan_offload=$(if $(CONFIG_ZTE_NPU_VLAN_OFFLOAD),1,0) usb_wan_egress=direct"
if new_mp not in z:
    if old_mp not in z:
        raise SystemExit(f"Could not find MODPARAMS.npu in {zte_mk}")
    zte_mk.write_text(z.replace(old_mp, new_mp, 1), encoding="utf-8")
    print("  [+] Enabled usb_wan_egress=direct default in", zte_mk)
PYTHEME
  rm -f tmp/.targetinfo tmp/.config-target.in bin/targets/zte/zx279133/packages/kmod-zte-npu-[0-9]*.apk
  rm -rf build_dir/target-*/linux-zte_zx279133/packages/ipkg-*/kmod-zte-npu build_dir/target-*/linux-zte_zx279133/packages/apk-*/kmod-zte-npu build_dir/target-*/linux-zte_zx279133/packages/.pkgdir/kmod-zte-npu build_dir/target-*/linux-zte_zx279133/packages/.pkgdir/kmod-zte-npu.installed

  echo "[*] Adding extension feed & updating feeds (no iStore feed)"
  zwrt_add_third_feed
  ./scripts/feeds update -a

  python3 - <<'PYLUCI'
from pathlib import Path

light_mk = Path("feeds/luci/collections/luci-light/Makefile")
s = light_mk.read_text(encoding="utf-8")
s2 = s.replace("+luci-theme-bootstrap", "+luci-theme-argon")
if s2 != s:
    light_mk.write_text(s2, encoding="utf-8")
    print("  [+] Updated", light_mk)
PYLUCI
  rm -f bin/packages/*/luci/luci-light*.apk bin/packages/*/luci/luci_*.apk
  rm -rf build_dir/target-*/luci-light*

  ./scripts/feeds update -i luci
  ./scripts/feeds install -a

  echo "[*] Configuring zte_g7615av5 Full (Argon-only, trimmed apps, USB-Net, 1 MiB SquashFS)"
  cat > .config <<'EOF'
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615av5=y
# Transit initramfs.itb is built separately by wsl_build_g7615av5.sh
# CONFIG_TARGET_ROOTFS_INITRAMFS is not set
CONFIG_TARGET_SQUASHFS_BLOCK_SIZE=1024
CONFIG_DEVEL=y
CONFIG_CCACHE=y

# Theme & storage/NAS/sharing LuCI apps (Argon-only; Design/Bootstrap/WinBox/FileTransfer/VSFTPD removed)
CONFIG_PACKAGE_luci-theme-argon=y
CONFIG_PACKAGE_luci-app-argon-config=y
CONFIG_PACKAGE_luci-i18n-argon-config-zh-cn=y
# CONFIG_PACKAGE_luci-theme-bootstrap is not set
# CONFIG_PACKAGE_luci-theme-design is not set
CONFIG_PACKAGE_luci-app-diskman=y
CONFIG_PACKAGE_luci-i18n-diskman-zh-cn=y
CONFIG_PACKAGE_luci-app-samba4=y
CONFIG_PACKAGE_luci-i18n-samba4-zh-cn=y
CONFIG_PACKAGE_luci-app-cifs-mount=y
CONFIG_PACKAGE_luci-i18n-cifs-mount-zh-cn=y
CONFIG_PACKAGE_luci-compat=y
CONFIG_PACKAGE_luci-lib-ipkg=y
CONFIG_PACKAGE_luci-ssl-openssl=y

# ZWRT built-in & router LuCI apps (OpenVPN Server, DDNS, Vlmcsd, fwupdate, FlowProxy, Lumen, IPTV, WireGuard LuCI removed)
# CONFIG_PACKAGE_luci-app-zte-iptv is not set
# CONFIG_PACKAGE_luci-i18n-zte-iptv-zh-cn is not set
# CONFIG_PACKAGE_zte-iptv-msd is not set
# CONFIG_PACKAGE_zte-iptv-omcproxy is not set
CONFIG_PACKAGE_luci-app-prism=y
# CONFIG_PACKAGE_luci-app-flowproxy is not set
# CONFIG_PACKAGE_luci-i18n-flowproxy-zh-cn is not set
# CONFIG_PACKAGE_luci-app-fwupdate is not set
# CONFIG_PACKAGE_fwupdate is not set
CONFIG_PACKAGE_luci-app-ttyd=y
CONFIG_PACKAGE_luci-i18n-ttyd-zh-cn=y
CONFIG_PACKAGE_luci-app-upnp=y
CONFIG_PACKAGE_luci-i18n-upnp-zh-cn=y
CONFIG_PACKAGE_luci-app-wol=y
CONFIG_PACKAGE_luci-i18n-wol-zh-cn=y
CONFIG_PACKAGE_luci-app-usteer=y
CONFIG_PACKAGE_luci-i18n-usteer-zh-cn=y
CONFIG_PACKAGE_luci-app-zte-audit=y
# CONFIG_PACKAGE_luci-app-lumen is not set
# CONFIG_PACKAGE_luci-proto-wireguard is not set
# Disabled on ZX279133: manual CPU frequency overrides can trigger bootloops (see #8)
# CONFIG_PACKAGE_cpufreq is not set
# CONFIG_PACKAGE_luci-app-cpufreq is not set
# CONFIG_PACKAGE_luci-i18n-cpufreq-zh-cn is not set
CONFIG_PACKAGE_luci-app-ramfree=y
CONFIG_PACKAGE_luci-i18n-ramfree-zh-cn=y
CONFIG_PACKAGE_kmod-crypto-chacha20poly1305=y

# Memory & diagnostics
CONFIG_PACKAGE_zram-swap=y
CONFIG_PACKAGE_kmod-zram=y
CONFIG_PACKAGE_kmod-inet-diag=y
CONFIG_PACKAGE_kmod-tcp-bbr=y
CONFIG_PACKAGE_ucode-mod-socket=y
CONFIG_PACKAGE_ss=y

# USB storage & filesystems (G7615AV5 has dual USB)
CONFIG_PACKAGE_kmod-usb-storage=y
CONFIG_PACKAGE_kmod-usb-storage-extras=y
CONFIG_PACKAGE_kmod-usb-storage-uas=y
CONFIG_PACKAGE_kmod-fs-ext4=y
CONFIG_PACKAGE_kmod-fs-exfat=y
CONFIG_PACKAGE_kmod-fs-ntfs3=y
CONFIG_PACKAGE_kmod-fs-vfat=y
CONFIG_PACKAGE_kmod-fs-cifs=y
CONFIG_PACKAGE_ntfs3-mount=y
CONFIG_PACKAGE_automount=y
CONFIG_PACKAGE_autosamba=y

# USB networking (4G/5G dongles, phone USB tethering, USB Ethernet)
CONFIG_PACKAGE_kmod-usb-net=y
CONFIG_PACKAGE_kmod-usb-net-rndis=y
CONFIG_PACKAGE_kmod-usb-net-cdc-ether=y
CONFIG_PACKAGE_kmod-usb-net-cdc-ncm=y
CONFIG_PACKAGE_kmod-usb-net-huawei-cdc-ncm=y
CONFIG_PACKAGE_kmod-usb-net-cdc-mbim=y
CONFIG_PACKAGE_kmod-usb-net-qmi-wwan=y
CONFIG_PACKAGE_kmod-usb-net-cdc-eem=y
CONFIG_PACKAGE_kmod-usb-net-cdc-subset=y
CONFIG_PACKAGE_kmod-usb-net-rtl8152=y
CONFIG_PACKAGE_kmod-usb-net-asix=y
CONFIG_PACKAGE_kmod-usb-net-asix-ax88179=y
CONFIG_PACKAGE_kmod-usb-net-aqc111=y
CONFIG_PACKAGE_kmod-usb-net-ipheth=y
CONFIG_PACKAGE_usbmuxd=y
CONFIG_PACKAGE_usb-modeswitch=y
CONFIG_PACKAGE_kmod-usb-serial=y
CONFIG_PACKAGE_kmod-usb-serial-option=y
CONFIG_PACKAGE_kmod-usb-serial-wwan=y
CONFIG_PACKAGE_kmod-usb-acm=y
CONFIG_PACKAGE_uqmi=y
CONFIG_PACKAGE_luci-proto-qmi=y
CONFIG_PACKAGE_umbim=y
CONFIG_PACKAGE_luci-proto-mbim=y
CONFIG_PACKAGE_comgt-ncm=y
CONFIG_PACKAGE_luci-proto-ncm=y
CONFIG_PACKAGE_usbutils=y

# CLI utilities
CONFIG_PACKAGE_bash=y
CONFIG_PACKAGE_unzip=y
CONFIG_PACKAGE_coreutils-timeout=y
CONFIG_PACKAGE_curl=y
CONFIG_PACKAGE_htop=y
CONFIG_PACKAGE_iperf3=y
CONFIG_PACKAGE_openssh-sftp-server=y
CONFIG_PACKAGE_nano=y
CONFIG_PACKAGE_lsblk=y
CONFIG_PACKAGE_blkid=y
EOF
  zwrt_make_image
}

collect_full() {
  zwrt_collect . '*g7615av5*squashfs-sysupgrade.bin' zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin
  zwrt_collect . '*g7615av5*.manifest'               zwrt-zte-zx279133-zte_g7615av5.manifest
  zwrt_finish_collect .
  if command -v unsquashfs >/dev/null 2>&1 && [ -f "$REPO_DIR/scripts/verify_full_firmware.sh" ]; then
    bash "$REPO_DIR/scripts/verify_full_firmware.sh" \
      "$REPO_DIR/firmware/zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin" \
      "$REPO_DIR/firmware/zwrt-zte-zx279133-zte_g7615av5.manifest" \
      "$REPO_DIR/firmware/sha256sums"
  fi
}

zwrt_main build_g7615av5_full.log build_full collect_full

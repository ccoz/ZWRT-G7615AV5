#!/usr/bin/env bash
# Build ZWRT for ZTE ZXHN G7615AV5 from source: WAN Router edition
# (USB-Net + 2.5G/GE WAN, MaoFan theme + dashboard, default LAN IP 192.168.10.1,
#  NPU usb_wan_egress=direct, PON/FTTR/Mesh/Usteer trimmed).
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
  rm -rf "$BUILD_DIR/package/luci-theme-winbox" \
         "$BUILD_DIR/package/luci-theme-maofan" \
         "$BUILD_DIR/package/luci-app-maofan" \
         "$BUILD_DIR/package/maofan-data" \
         "$BUILD_DIR/package/maofan-stun"

  echo "[*] Installing MaoFan theme & dashboard packages (huladabang/luci-theme-maofan)"
  local mf_cache="${MAOFAN_SRC:-$HOME/luci-theme-maofan}"
  if [ -z "${MAOFAN_SRC:-}" ]; then
    if [ -d "$mf_cache/.git" ]; then
      git -C "$mf_cache" fetch --depth 1 origin main && git -C "$mf_cache" reset --hard FETCH_HEAD
    else
      rm -rf "$mf_cache"
      git clone --depth 1 https://github.com/huladabang/luci-theme-maofan.git "$mf_cache"
    fi
  fi
  for pkg in luci-theme-maofan luci-app-maofan maofan-data maofan-stun; do
    cp -a "$mf_cache/packages/$pkg" "$BUILD_DIR/package/$pkg"
    find "$BUILD_DIR/package/$pkg" -type d -exec chmod 0755 {} +
    find "$BUILD_DIR/package/$pkg" -type f -exec chmod 0644 {} +
  done
  # Make MaoFan the active default theme on first boot
  cat > "$BUILD_DIR/package/luci-theme-maofan/root/etc/uci-defaults/30-luci-theme-maofan" <<'MFEOF'
#!/bin/sh
uci -q set luci.themes.Maofan=/luci-static/maofan
uci -q set luci.main.mediaurlbase=/luci-static/maofan
uci commit luci
exit 0
MFEOF
  chmod 0755 \
    "$BUILD_DIR/package/luci-theme-maofan/root/etc/uci-defaults/30-luci-theme-maofan" \
    "$BUILD_DIR/package/maofan-data/root/etc/init.d/maofan-collector" \
    "$BUILD_DIR/package/maofan-data/root/usr/libexec/maofan-run" \
    "$BUILD_DIR/package/maofan-data/root/usr/libexec/maofan-upgrade.sh" \
    "$BUILD_DIR/package/maofan-data/root/usr/libexec/rpcd/maofan"

  echo "[*] Staging custom rootfs overlay (files/: ZRAM/NTP/LAN multicast tuning)"
  zwrt_stage_overlay files

  echo "[*] Applying WAN-edition board defaults (MaoFan theme, no PON/FTTR/Mesh UI, 192.168.10.1, usb_wan_egress=direct)"
  python3 - <<'PYWAN'
from pathlib import Path

# 1. pon-onus.mk: switch default theme to MaoFan and drop luci-app-zte-pon (+ zh-cn)
pon_mk = Path("target/linux/zte/image/pon-onus.mk")
s = pon_mk.read_text(encoding="utf-8")
s2 = s.replace("luci-theme-bootstrap luci-theme-design", "luci-theme-maofan")
s2 = s2.replace("zte-pon-tools luci-app-zte-pon luci-i18n-zte-pon-zh-cn", "zte-pon-tools")
if s2 != s:
    pon_mk.write_text(s2, encoding="utf-8")
    print("  [+] Updated", pon_mk)

# 2. Config.in: drop forced selects for luci-proto-wireguard and luci-app-zte-pon
cfg_in = Path("target/linux/zte/image/Config.in")
c = cfg_in.read_text(encoding="utf-8")
c2 = "\n".join(
    line for line in c.splitlines()
    if "select PACKAGE_luci-proto-wireguard" not in line
    and "select PACKAGE_luci-app-zte-pon" not in line
) + "\n"
if c2 != c:
    cfg_in.write_text(c2, encoding="utf-8")
    print("  [+] Updated", cfg_in)

# 3. zte_g7615av5.mk: remove FTTR (zte-fttrd, luci-app-zte-fttr) and Mesh (zmesh*)
board_mk = Path("target/linux/zte/image/boards/community/zte_g7615av5.mk")
b = board_mk.read_text(encoding="utf-8")
drop_board = {"zte-fttrd", "luci-app-zte-fttr", "zmesh-agent", "zmeshd", "zmesh-ctl", "luci-app-zmesh"}
b_lines = []
for line in b.splitlines():
    tok = line.strip().rstrip("\\").strip()
    if tok in drop_board:
        continue
    b_lines.append(line)
# Ensure last package line in DEVICE_PACKAGES does not have a dangling trailing backslash
for i in range(len(b_lines) - 1):
    if b_lines[i + 1].strip().startswith("SUPPORTED_DEVICES") and b_lines[i].rstrip().endswith("\\"):
        b_lines[i] = b_lines[i].rstrip()[:-1].rstrip()
b2 = "\n".join(b_lines) + "\n"
if b2 != b:
    board_mk.write_text(b2, encoding="utf-8")
    print("  [+] Updated", board_mk)

# 4. zte.mk: default npu module parameter to usb_wan_egress=direct
zte_mk = Path("package/kernel/linux/modules/zte.mk")
z = zte_mk.read_text(encoding="utf-8")
old_mp = "MODPARAMS.npu:=vlan_offload=$(if $(CONFIG_ZTE_NPU_VLAN_OFFLOAD),1,0)"
new_mp = "MODPARAMS.npu:=vlan_offload=$(if $(CONFIG_ZTE_NPU_VLAN_OFFLOAD),1,0) usb_wan_egress=direct"
if new_mp not in z:
    if old_mp not in z:
        raise SystemExit(f"Could not find MODPARAMS.npu in {zte_mk}")
    zte_mk.write_text(z.replace(old_mp, new_mp, 1), encoding="utf-8")
    print("  [+] Enabled usb_wan_egress=direct default in", zte_mk)

# 5. Default LAN IP: 192.168.1.1 -> 192.168.10.1 (config_generate + 99-zte-onu-network)
cfg_gen = Path("package/base-files/files/bin/config_generate")
cg = cfg_gen.read_text(encoding="utf-8")
old_cg = 'lan) ipad=${ipaddr:-"192.168.1.1"} ;;'
new_cg = 'lan) ipad=${ipaddr:-"192.168.10.1"} ;;'
if new_cg not in cg:
    if old_cg not in cg:
        raise SystemExit(f"Could not find default LAN IP in {cfg_gen}")
    cfg_gen.write_text(cg.replace(old_cg, new_cg, 1), encoding="utf-8")
    print("  [+] Set default LAN IP 192.168.10.1 in", cfg_gen)

onu_net = Path("package/zte/zte-pon-tools/files/99-zte-onu-network")
on = onu_net.read_text(encoding="utf-8")
old_on = "uci -q set network.lan.ipaddr=192.168.1.1"
new_on = "uci -q set network.lan.ipaddr=192.168.10.1"
if new_on not in on:
    if old_on not in on:
        raise SystemExit(f"Could not find default LAN IP in {onu_net}")
    onu_net.write_text(on.replace(old_on, new_on, 1), encoding="utf-8")
    print("  [+] Set default LAN IP 192.168.10.1 in", onu_net)

# 6. Keep underlying zte-pon-tools for factory MACs & laser gate, but disable PON optical TX by default
pon_cfg = Path("package/zte/zte-pon-tools/files/pon.config")
pc = pon_cfg.read_text(encoding="utf-8")
old_pc = "\toption enabled '1'"
new_pc = "\toption enabled '0'"
if old_pc in pc:
    pon_cfg.write_text(pc.replace(old_pc, new_pc, 1), encoding="utf-8")
    print("  [+] Disabled default PON optical TX in", pon_cfg)
PYWAN
  rm -f tmp/.targetinfo tmp/.config-target.in \
        bin/targets/zte/zx279133/packages/kmod-zte-npu-[0-9]*.apk \
        bin/targets/zte/zx279133/packages/base-files*.apk \
        bin/packages/*/base/zte-pon-tools*.apk \
        bin/packages/*/base/luci-theme-maofan*.apk \
        bin/packages/*/base/luci-app-maofan*.apk \
        bin/packages/*/base/maofan-data*.apk \
        bin/packages/*/base/maofan-stun*.apk
  rm -rf build_dir/target-*/linux-zte_zx279133/packages/ipkg-*/kmod-zte-npu \
         build_dir/target-*/linux-zte_zx279133/packages/apk-*/kmod-zte-npu \
         build_dir/target-*/linux-zte_zx279133/packages/.pkgdir/kmod-zte-npu \
         build_dir/target-*/linux-zte_zx279133/packages/.pkgdir/kmod-zte-npu.installed \
         build_dir/target-*/linux-zte_zx279133/base-files* \
         build_dir/target-*/zte-pon-tools* \
         build_dir/target-*/luci-theme-maofan* \
         build_dir/target-*/luci-app-maofan* \
         build_dir/target-*/maofan-data* \
         build_dir/target-*/maofan-stun*

  echo "[*] Updating feeds (no iStore / no openwrt-third needed)"
  rm -rf package/feeds/third feeds/third feeds/third.index feeds/third.tmp
  git -C feeds/luci checkout -- . 2>/dev/null || true
  ./scripts/feeds update -a

  python3 - <<'PYLUCI'
import re
from pathlib import Path

light_mk = Path("feeds/luci/collections/luci-light/Makefile")
s = light_mk.read_text(encoding="utf-8")
s2 = re.sub(r"\+luci-theme-[A-Za-z0-9_-]+", "+luci-theme-maofan", s)
if s2 != s:
    light_mk.write_text(s2, encoding="utf-8")
    print("  [+] Updated", light_mk)

luci_cfg = Path("feeds/luci/modules/luci-base/root/etc/config/luci")
lc = luci_cfg.read_text(encoding="utf-8")
lc2 = re.sub(r"option mediaurlbase \S+", "option mediaurlbase /luci-static/maofan", lc)
if lc2 != lc:
    luci_cfg.write_text(lc2, encoding="utf-8")
    print("  [+] Set default mediaurlbase=/luci-static/maofan in", luci_cfg)
PYLUCI
  rm -f bin/packages/*/luci/luci-light*.apk bin/packages/*/luci/luci_*.apk bin/packages/*/luci/luci-base*.apk
  rm -rf build_dir/target-*/luci-light* build_dir/target-*/luci-base*

  ./scripts/feeds update -i luci
  ./scripts/feeds install -a

  echo "[*] Configuring zte_g7615av5 WAN edition (MaoFan theme, 192.168.10.1, USB-Net, no PON/FTTR/Mesh/Usteer)"
  cat > .config <<'EOF'
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615av5=y
# Transit initramfs.itb is built separately by wsl_build_g7615av5.sh
# CONFIG_TARGET_ROOTFS_INITRAMFS is not set
CONFIG_TARGET_SQUASHFS_BLOCK_SIZE=1024
CONFIG_DEVEL=y
CONFIG_CCACHE=y

# Theme & dashboard (MaoFan-only; Argon/Design/Bootstrap/WinBox removed)
CONFIG_PACKAGE_luci-theme-maofan=y
CONFIG_PACKAGE_luci-app-maofan=y
CONFIG_PACKAGE_maofan-data=y
CONFIG_PACKAGE_maofan-stun=y
# CONFIG_PACKAGE_luci-theme-argon is not set
# CONFIG_PACKAGE_luci-app-argon-config is not set
# CONFIG_PACKAGE_luci-i18n-argon-config-zh-cn is not set
# CONFIG_PACKAGE_luci-theme-bootstrap is not set
# CONFIG_PACKAGE_luci-theme-design is not set

# Storage / NAS / sharing LuCI apps (FileTransfer & VSFTPD removed)
CONFIG_PACKAGE_luci-app-diskman=y
CONFIG_PACKAGE_luci-i18n-diskman-zh-cn=y
CONFIG_PACKAGE_luci-app-samba4=y
CONFIG_PACKAGE_luci-i18n-samba4-zh-cn=y
CONFIG_PACKAGE_luci-app-cifs-mount=y
CONFIG_PACKAGE_luci-i18n-cifs-mount-zh-cn=y
CONFIG_PACKAGE_luci-compat=y
CONFIG_PACKAGE_luci-lib-ipkg=y
CONFIG_PACKAGE_luci-ssl-openssl=y

# Router LuCI apps (PON UI, FTTR, Mesh, Usteer, IPTV, FlowProxy, Lumen, WireGuard UI, OpenVPN, DDNS, Vlmcsd, fwupdate removed)
# CONFIG_PACKAGE_luci-app-zte-pon is not set
# CONFIG_PACKAGE_luci-i18n-zte-pon-zh-cn is not set
# CONFIG_PACKAGE_zte-fttrd is not set
# CONFIG_PACKAGE_luci-app-zte-fttr is not set
# CONFIG_PACKAGE_zmeshd is not set
# CONFIG_PACKAGE_zmeshd-ir is not set
# CONFIG_PACKAGE_zmesh-agent is not set
# CONFIG_PACKAGE_zmesh-ctl is not set
# CONFIG_PACKAGE_luci-app-zmesh is not set
# CONFIG_PACKAGE_luci-i18n-zmesh-zh-cn is not set
# CONFIG_PACKAGE_usteer is not set
# CONFIG_PACKAGE_luci-app-usteer is not set
# CONFIG_PACKAGE_luci-i18n-usteer-zh-cn is not set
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

# ZWRT-G7615AV5 — ZTE ZXHN G7615AV5 免拆一键备份与 ZWRT 刷机工具包

基于 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)（ImmortalWrt `25.12-SNAPSHOT` + **Linux 7.3.8** + **ZFP V4.0 全栈硬件加速**），面向 **中国移动 ZTE ZXHN G7615AV5（FTTR 主网关，vid=104，256 MiB SPI-NAND）** 打造的**免拆机纯 Telnet 自动化全分区备份 + 两阶段安全刷机套件**，并提供 **高大全版（Full + iStore）** 与 **精简版（Lite）** 双版本预编译固件。

> ⚠️ **仅限 ZTE ZXHN G7615AV5（`vid=104`，`kernel @ 0x01700000`）使用！严禁跨机型刷写！**

---

## 一、双版本固件对比（见 [Releases](https://github.com/vhu231/ZWRT-G7615AV5/releases)）

| 版本 | 适用场景 | 体积 / 可用 `/overlay` | 核心特性与内置软件 |
| :--- | :--- | :--- | :--- |
| **高大全版 (`Full`)** *(推荐)* | 一步到位日常主力 | `~34 MiB`<br>剩余 **`158 MiB`** | 完整 ZWRT 硬件加速 + **iStore 应用商店 (`luci-app-store`)** + `Argon` 主题 + `luci-app-zte-iptv` + `luci-app-prism` + `luci-app-flowproxy` + `luci-app-fwupdate` + `Diskman` + `Samba4` + `CIFS` + `FileTransfer` + `TTYD` + `DDNS` + `UPnP` + `WOL` + `usteer` 漫游 + 双 USB 存储（ext4/exFAT/NTFS3/FAT）+ **ZRAM 内存压缩** + `ss`/`htop`/`iperf3`/`curl`/`nano` + 已内置 `/etc/board.json` 并发修复（[fxfall/ZWRT#218](https://github.com/fxfall/ZWRT/pull/218)）与 `ZX279051` 软件 NBASE-T 2.5G 兜底（[fxfall/ZWRT#219](https://github.com/fxfall/ZWRT/pull/219)） |
| **精简版 (`Lite`)** | 极简稳定 / 自定义按需装包 | `~17 MiB`<br>剩余 **`173 MiB`** | 纯净 ZWRT 官方默认配置：NPU ZFP V4.0 硬件转发、原生 `mt76` Wi-Fi 6 + 0-CPU WOE、原生 Combo PON（XG-PON / GPON / 10G-EPON）、NPU Smart SQM v5、BTTL SEC 硬件加密、`luci-theme-design` |

*(两版均共用精简版 `initramfs.itb` 作为阶段 1 过渡内存镜像；均已实机通过 `zwrt-ppu-selftest --quick` **9/9 PASS**。)*

---

## 二、一键免拆部署教程（支持多台批量刷机）

### 第 1 步：下载仓库与 Release 固件/工具
1. 克隆或下载本仓库到本地目录（例如 `C:\ZWRT-G7615AV5`），确保本机已安装 **Python 3** 和 Windows 自带 **OpenSSH (`ssh`)**。
2. 前往本仓库 [Releases](https://github.com/vhu231/ZWRT-G7615AV5/releases) 下载对应文件并按如下路径放置：
   - `tools\zteOnu.exe` ← `zteOnu-v3-windows-amd64.exe`（改名为 `zteOnu.exe`，支持 2024–2026 V3 协议）
   - `tools\mtd_flash_aarch64` ← `mtd_flash_aarch64`（静态 ARM64 坏块安全烧录器）
   - `firmware\lite\zwrt-zte-zx279133-zte_g7615av5-initramfs.itb` ← `zwrt-g7615av5-transit-initramfs.itb`
   - `firmware\full\zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin` ← `zwrt-g7615av5-full-istore-squashfs-sysupgrade.bin`
   - `firmware\lite\zwrt-zte-zx279133-zte_g7615av5-squashfs-sysupgrade.bin` ← `zwrt-g7615av5-lite-squashfs-sysupgrade.bin`（如需精简版）

### 第 2 步：电脑网卡前置设置（**必做前提**，批量刷多台只需设置一次）
以**管理员身份**打开 PowerShell，将直连光猫的网卡（示例为 `以太网 2`，请替换为你的实际网卡名）修改物理 MAC 为 `000729553557`，并**先设置静态 IP `192.168.1.100 / 255.255.255.0 / 网关 192.168.1.1`**：

```powershell
# 1. 修改直连网卡物理 MAC（中兴 webFac V3 校验要求）
Set-NetAdapterAdvancedProperty -Name "以太网 2" -RegistryKeyword "NetworkAddress" -RegistryValue "000729553557"
Restart-NetAdapter -Name "以太网 2"

# 2. 设置静态 IP（单网卡标准环境，带网关 192.168.1.1）
netsh interface ip set address "以太网 2" static 192.168.1.100 255.255.255.0 192.168.1.1

# 注意：如果你的电脑还有另一张网卡（如主网）下也存在 192.168.1.1，
# 请省略末尾网关参数，避免默认路由冲突：
# netsh interface ip set address "以太网 2" static 192.168.1.100 255.255.255.0
```

> **为什么要先设静态 IP？** 过渡内存版或旧版精简固件在首次启动时可能未开启 LAN DHCP（见上游 [fxfall/ZWRT#217](https://github.com/fxfall/ZWRT/issues/217) 与修复 [PR #218](https://github.com/fxfall/ZWRT/pull/218)，本仓库高大全版已内置该修复），先设静态 IP 可确保全程无缝衔接。

### 第 3 步：连接光猫并一键刷机
1. **拔掉光猫光纤**，接通电源，网线直连电脑与光猫 **LAN3 或 LAN4 千兆口**。
   > ⚠️ **网口提示**：进入固件恢复模式（`initramfs`）阶段插 2.5G 口（`lan1`）可能会出现链路闪断，**刷机全程请优先插光猫的 LAN3 或 LAN4 口**。
2. 等待光猫启动完成，双击运行 **`一键刷机_G7615AV5.bat`**，按提示选择 **`[1] 高大全版`** 或 **`[2] 精简版`**。
3. 脚本将全自动完成以下安全闭环（全程约 5~6 分钟，**期间切勿断电或拔网线**）：
   - **自动开 Telnet**：调用 V3 版 `zteOnu.exe`（移动版 `webFac` 走 **80 端口**，默认超密 `CMCCAdmin / aDm8H%MdA`）；
   - **强制全分区备份**：备份 `mtd1`~`mtd11`（255 MiB 全部分区 + `setmac` + 原厂 U-Boot `env`）至 `backups\G7615AV5_<SN>_<MAC>_<时间戳>\`，**逐分区双向校验 SHA-256**；
   - **阶段 1（原厂 Telnet 内）**：校验当前运行槽位不是 `kernel1`，使用静态 `mtd_flash_aarch64` 进行写入前全块坏块扫描，将 `initramfs.itb` 写入空闲 `mtd7 (kernel1 @ 0x01700000)` 并逐比特回读校验，再精准更新 `/dev/mtd1 @ 0x280000` 单个 128 KiB 环境变量块（内置 `; zxboot` 失败自动回退），重启进入 ZWRT 内存版；
   - **阶段 2（ZWRT 内存版 SSH 内）**：校验机型 `zte,g7615av5` 与 `mtd7=ubi`，上传所选版本 `squashfs-sysupgrade.bin` 并校验 SHA-256，执行 `ubiformat /dev/mtd7 -y && sysupgrade -n`；
   - **阶段 3（正式版自动验收）**：等待重启上线，自动核验 `/etc/board.json`、LAN DHCP、`/overlay` 空间并运行 `zwrt-ppu-selftest --quick`。

### 第 4 步：刷机完成与网卡恢复
- 刷完后浏览器访问 **`http://192.168.1.1`**（用户名 `root`，默认无密码）。
- 全部机器刷完后，可恢复电脑网卡原 MAC 与 DHCP：
  ```powershell
  Remove-NetAdapterAdvancedProperty -Name "以太网 2" -RegistryKeyword "NetworkAddress"
  Restart-NetAdapter -Name "以太网 2"
  netsh interface ip set address "以太网 2" dhcp
  ```

---

## 三、实机验收数据（ZTE ZXHN G7615AV5，高大全版）

```text
# /etc/board.json 核心字段 & LAN DHCP（首次开机自动生效）
zte,g7615av5 | protocol=static | phy0 + phy1 完整保留
dhcp.lan.dhcpv4='server' | dnsmasq listening on 0.0.0.0:67

# 存储与内存
/dev/ubi0_1  165.2M  Used 96.0K  Available 160.4M  /overlay
Mem: 218 MiB available  |  ZRAM Swap: 190 MiB

# zwrt-ppu-selftest --quick
SUMMARY: PASS=9  FAIL=0  SKIP=0  TOTAL=9
```

---

## 四、常见问题与进阶用法

- **自定义超管密码**（若某批次不是 `CMCCAdmin / aDm8H%MdA`）：
  ```powershell
  python scripts\flash_g7615av5.py --edition full --bind-ip 192.168.1.100 --web-user <账号> --web-pass <密码>
  ```
- **仅备份全分区不刷机**：双击运行 `仅备份全分区_G7615AV5.bat`。
- **精简版首次启动若未开启 LAN DHCP（临时修复）**：
  ```bash
  rm -f /etc/board.json && /bin/board_detect /etc/board.json && /sbin/wifi config
  uci set dhcp.lan.dhcpv4='server' && uci commit dhcp && /etc/init.d/dnsmasq restart
  ```
- **自行在 WSL Debian 从源码复现编译**：
  - 精简版：`wsl -d Debian -u root -- bash /mnt/c/.../scripts/wsl_build_g7615av5.sh`
  - 高大全版：`wsl -d Debian -u root -- bash /mnt/c/.../scripts/wsl_build_g7615av5_full.sh`
- **极端情况 TTL 救回原厂**（3.3V USB-TTL，`115200 8N1`，严禁接 VCC，中断进 U-Boot）：
  ```text
  setenv bootcmd 'zxboot'
  setenv mtdparts 'mtdparts=spi-nand0:256m@0x0(whole flash),3m@0x0(u-boot),2m@0x300000(others),2m@0x500000(parameter tags),2m@0x700000(wlan),8m@0x900000(usercfg),6m@0x1100000(middle),48m@0x1700000(kernel1),48m@0x4700000(kernel2),44m@0x7700000(osgi1),44m@0xa300000(osgi2),49m@0xcf00000(plugin_data),48m@0x1700000(rootfs1),48m@0x4700000(rootfs2),'
  saveenv
  reset
  ```

## 致谢与许可证

- [fxfall/ZWRT](https://github.com/fxfall/ZWRT) — ZX279133 / ZX279132 平台与 ZFP V4.0 硬件加速底座
- [Septrum101/zteOnu](https://github.com/Septrum101/zteOnu) — 中兴光猫 `webFac` V3 开 Telnet 工具
- [linkease/istore](https://github.com/linkease/istore) & [Heroicus/ZWRT-G100S-17N3](https://github.com/Heroicus/ZWRT-G100S-17N3) — iStoreOS 套件与 ZTE 光猫调优参考

### 许可证说明（License）

- **下游原创内容（MIT）**：本仓库原创的自动化备份/刷机脚本、烧录辅助工具源码、批处理入口与文档（`scripts/`、`tools/mtd_flash.c`、`*.bat`、`README.md`）采用 **[MIT License](LICENSE)** 开源。
- **上游固件与第三方组件（跟随各自上游协议）**：Release 中发布的预编译固件镜像及第三方工具严格遵循其各自上游开源许可证——OpenWrt / ImmortalWrt / [fxfall/ZWRT](https://github.com/fxfall/ZWRT) 内核与平台层遵循 **GPL-2.0-only**，[Septrum101/zteOnu](https://github.com/Septrum101/zteOnu) 及 iStoreOS 生态各软件包均遵循其对应上游开源许可证。

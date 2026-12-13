#!/usr/bin/env bash
set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
LOG="/mnt/c/Users/YuanChu/ZWRT-G7615AV5/build_g7615av5.log"
mkdir -p /mnt/c/Users/YuanChu/ZWRT-G7615AV5/firmware

echo "=== [1/4] Syncing ZWRT repo to /home/yuanchu/zwrt-build (top-level excludes only) ===" | tee "$LOG"
su - yuanchu -c '
  set -euo pipefail
  export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
  mkdir -p ~/zwrt-build
  rsync -a --delete \
    --exclude="/bin/" \
    --exclude="/build_dir/" \
    --exclude="/staging_dir/" \
    --exclude="/tmp/" \
    --exclude="/dl/" \
    --exclude="/feeds/" \
    --exclude="/package/feeds/" \
    --exclude="/.config" \
    --exclude="/.config.old" \
    /mnt/c/Users/YuanChu/ZWRT/ ~/zwrt-build/
  cd ~/zwrt-build
  echo "=== [2/4] Updating & installing feeds ==="
  ./scripts/feeds update -a
  ./scripts/feeds install -a
  echo "=== [3/4] Configuring zte_g7615av5 (+ initramfs) ==="
  cat > .config <<EOF
CONFIG_TARGET_zte=y
CONFIG_TARGET_zte_zx279133=y
CONFIG_TARGET_zte_zx279133_DEVICE_zte_g7615av5=y
CONFIG_TARGET_ROOTFS_INITRAMFS=y
EOF
  make defconfig
  make tools/missing-macros/clean
  echo "=== [4/4] Building zte_g7615av5 (-j$(nproc)) ==="
  make download -j"$(nproc)"
  make -j"$(nproc)"
  cp -v bin/targets/zte/zx279133/*g7615av5* /mnt/c/Users/YuanChu/ZWRT-G7615AV5/firmware/
  cp -v bin/targets/zte/zx279133/sha256sums /mnt/c/Users/YuanChu/ZWRT-G7615AV5/firmware/ 2>/dev/null || true
' >> "$LOG" 2>&1
echo "=== BUILD COMPLETE ===" | tee -a "$LOG"
ls -lh /mnt/c/Users/YuanChu/ZWRT-G7615AV5/firmware/ | tee -a "$LOG"
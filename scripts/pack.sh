#!/bin/bash
set -e
KERNEL=$1
OUT=${2:-/root/work/boot-ksu.img}
MK=/mnt/d/kernel_work/KernelSU-matepad11/tools/vendor/mkbootimg/mkbootimg.py
CMDLINE="earlycon=msm_geni_serial,0xa90000 androidboot.hardware=qcom androidboot.console=ttyMSM0 androidboot.memcg=1 lpm_levels.sleep_disabled=1 video=vfb:640x400,bpp=32,memsize=3072000 msm_rtb.filter=0x237 service_locator.enable=1 androidboot.usbcontroller=a600000.dwc3 swiotlb=2048 loop.max_part=7 cgroup.memory=nokmem,nosocket reboot=panic_warm androidboot.selinux=enforce unmovable_isolate1=2:256M,3:312M,4:348M buildvariant=user"
python3 "$MK" \
  --kernel "$KERNEL" --ramdisk /root/work/boot_unpack/ramdisk --dtb /root/work/boot_unpack/dtb \
  --cmdline "$CMDLINE" --base 0x0 --kernel_offset 0x00008000 --ramdisk_offset 0x02000000 \
  --tags_offset 0x00000100 --dtb_offset 0x01f00000 --pagesize 4096 --header_version 2 \
  --os_version 11.0.0 --os_patch_level 2020-11 -o /root/work/_newboot.img
cp /root/work/stock_boot.img "$OUT"
dd if=/root/work/_newboot.img of="$OUT" conv=notrunc status=none
dd if=/dev/zero of="$OUT" bs=1 seek=24449024 count=4096 conv=notrunc status=none
SIZE=$(stat -c %s "$OUT")
echo "输出: $OUT  大小: $SIZE"
[ "$SIZE" -eq 100663296 ] && echo "✅ 分区大小正确 (96 MiB)" || echo "❌ 大小不符"
sha256sum "$OUT"

#!/bin/bash
cd /root/src/dby-net || exit 1
make ARCH=arm64 CC=clang-11 CROSS_COMPILE=aarch64-linux-gnu- KCFLAGS="-Wno-error -Wno-unknown-warning-option" -j12 Image.gz > /root/build_nova43.log 2>&1
echo "make_rc=$?"
tail -8 /root/build_nova43.log | cut -c1-200
ls -la /root/src/dby-net/arch/arm64/boot/Image.gz

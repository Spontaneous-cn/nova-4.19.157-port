# Nova 4.19.157 Port — SukiSU-Nova for Huawei MatePad 11 (DBY-W09)

把 **SukiSU-Nova（KernelSU-Next 分支）** 移植到 **华为 MatePad 11（DBY-W09）** 的 4.19.157 内核上。
这份仓库是移植完成后的最终快照（2026-12-25，内核 **#33**）。

## 验证状态（kernel #33）

| 项目 | 结果 |
|---|---|
| `uname -a` | `4.19.157-perf #33 SMP PREEMPT Fri Dec 25 13:24:07 UTC 2026 aarch64` |
| SELinux | Enforcing |
| root | `su -c id` → `uid=0`, `context=u:r:ksu:s0` |
| Zygisk Next 1.5.3-880 | `inject_state:1`，`zygote_states:3`（zygote / zygote_secondary / arkinit 全部注入成功） |
| LSPosed 2.2.3 (7982) | 已激活（`modules64:1,zygisk_lsposed`） |
| 设备 | Huawei MatePad 11 `DBY-W09`，HarmonyOS 4.2.0.208 / Android 12 (SDK 31) |

## 仓库结构

```
kernel/     内核源码树（4.19.157-perf，dby-net），含全部移植修改
kernelsu/   KernelSU 驱动源码（SukiSU-Nova）。kernel/drivers/kernelsu 是指向它的相对符号链接
docs/       移植记录：NEXT_SESSION.md（完整踩坑记录）、NOVA_PORT_ASSESSMENT.md
scripts/    build43.sh（编 #33 的构建命令）、pack.sh（Image.gz → boot.img）
artifacts/  boot_nova_clean33.img、Image_nova_clean33.gz、SHA256SUMS.txt（仅用于个人刷机/研究）
```

## 构建

环境：Ubuntu 22.04（WSL 也行），`clang-11`，`aarch64-linux-gnu-gcc`，`python3`。

```bash
cd kernel
make ARCH=arm64 CC=clang-11 CROSS_COMPILE=aarch64-linux-gnu- \
     KCFLAGS="-Wno-error -Wno-unknown-warning-option" -j12 Image.gz
```

要点：

- **必须**带 `KCFLAGS="-Wno-error -Wno-unknown-warning-option"`：否则 Qualcomm audio / lcdkit 的
  `-Wno-unused-but-set-variable` 会被 clang-11 当 unknown warning option（-Werror）处理，编不过。
- 从 PowerShell 调 WSL 时不要把双引号塞进 `bash -lc '...'`，要用脚本文件（`scripts/build43.sh` 就是）。
- 生成的 `kernel/arch/arm64/boot/Image.gz` 用 `scripts/pack.sh` 包回 boot 镜像；
  脚本里的 `boot_unpack`（stock ramdisk/dtb）路径要改成你自己从原机提取的目录。

## 移植做了哪些关键改动（详见 docs/NEXT_SESSION.md）

1. **4.19 兼容层**：新增 `file_wrapper` / `seccomp_cache` / `pkg_observer` / `allowlist` /
   `app_profile` / `cpu_spoof` / `supercall` 等 4.19 需要的 shim；回移 `path_mount`、`path_umount`、
   `seccomp_filter_release`。
2. **arm64 inline hook**：`hook/arm64/patch_memory.c` 的 `phys_from_virt()` 在 4.19 不认
   PUD/PMD block mapping → 加 `pud_sect()/pmd_sect()` 判断。
3. **SELinux 4.19 原地改策略**：`selinux/rules.c`、`selinux/sepolicy.c` 用 4.19 的 policydb API
   重写；应用规则后必须 `ss->latest_granting++` 再 `reset_avc_cache(ss->latest_granting)`
   （否则 `latest_notif` 不一致 → avc 插入被拒 → 卡第一屏）。
4. **debug 清理**：删掉 klog 持久化 worker、printk hook、测试用 unlink(disable) 等调试代码。

## Zygisk Next 注意

- Zygisk Next **1.5.3** 启动的 `verify1` 会扫**整个模块目录**做完整性校验。
  目录里不能留任何清单外的文件——之前把 `sepolicy.rule` 备份成 `sepolicy.rule.bak` 留在
  `/data/adb/modules/zygisksu/` 里，就导致 `verify1 failed` → `Module files corrupted`
  → 之后 `Last injection failed!`。

## 已知问题

- 4.19 上两条 sepolicy rule 仍会报失败（`allow zygote zygote capability sys_chroot`、
  `allow zygote nsfs file { open read }`，因为 `nsfs` 类型不存在），不影响开机 / su / zygisk。
- 仅供 4.19.157 (DBY-W09) 使用，刷机有风险，请先备份 boot 分区。
- 不支持selinux隐藏

## Credits & License

- KernelSU-Next / SukiSU-Nova（GPL），作者与贡献者见 `kernelsu/` 内源码与 LICENSE。
- 内核源码基于华为开源内核（GPL-2.0，见 `kernel/COPYING`）。
- Zygisk Next / LSPosed：本项目未包含它们的源码。
- 本仓库的内核修改同样按 GPL-2.0 发布；`artifacts/` 里的 boot 镜像仅供个人刷机/研究，
  含原厂 ramdisk/dtb，请自行判断是否适合再分发。

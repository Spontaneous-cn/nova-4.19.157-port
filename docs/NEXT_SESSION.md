# MatePad 11 自编内核 / KernelSU-Next 接续文档

> 记录时间：2026-12-06 00:30
> 设备：DBY-W09 / HarmonyOS 4.2.0.208(C00E100) / 4.19.157-perf

---

## 一、今晚的重大突破

### 结论：自编内核**能**开机

| 构建 | 配置 | KSU | 结果 |
|---|---|---|---|
| CoWave defconfig | 4.2 设备配置 | 内建 | ❌ 卡第一屏（57.4 MB） |
| 原厂 stock 配置 | 4.2 原厂 | 内建 | ❌ 卡第一屏（57.4 MB） |
| **WQSQW 配置** | 取自能开机的内核 | 内建（我们的 4.19 补丁） | ❌ 卡第一屏（53.2 MB） |
| **WQSQW 配置** | 同上 | **无 KSU** | ✅ **正常开机**（53.2 MB） |

**核心结论：**
1. 4.0 开源源码 + WQSQW 配置 = **能开机**，之前"4.0 源码不兼容 4.2"的说法是错的
2. 失败原因是 **KernelSU（tiann 版）的 4.19 回溯补丁**，不是源码树
3. 尺寸对比是硬证据：我们的 53,219,344 vs 他的 53,215,248（只差 4 KB）

---

## 二、当前环境状态（WSL Ubuntu-22.04）

### 源码树

| 路径 | 说明 |
|---|---|
| `/root/src/dby-net` | **主力工作树**（干净 yunsmall 树 + KSU-Next 集成） |
| `/root/src/dby-yun` | 旧树（含 CoWave 4.19 补丁，已不用） |
| `/root/src/ksunext` | KernelSU-Next **v3.4.2** 源码 |

### dby-net 树已做的改动

```
drivers/kernelsu            → 软链 /root/src/ksunext/kernel
drivers/Makefile:235        → obj-$(CONFIG_KSU) += kernelsu/
drivers/Kconfig:307         → source "drivers/kernelsu/Kconfig"
arch/Kconfig                → KPROBES 的 "&& HUAWEI_KERNEL_DEBUG" 依赖已去掉
arch/Kconfig                → 新增 config KRETPROBES（def_bool y / depends on KPROBES && HAVE_KRETPROBES）
arch/Kconfig.bak            → 原始备份
```

### 配置文件

```
/root/src/dby-net/.config                  ← 当前（WQSQW 配置 + KSU-Next 选项）
D:\kernel_work\configs\config_WQSQW_GKI.txt  ← WQSQW 原配置（基准，别动）
```

关键选项：`CONFIG_KPROBES=y`、`CONFIG_KRETPROBES=y`、`CONFIG_KSU=y`、`CONFIG_MODULES=y`、`MODULE_SIG` 关闭、`MODVERSIONS=y`

---

## 三、明天的第一步：补 6 个兼容头文件

KernelSU-Next v3.4.2 **实际用了 5.x/6.x 的头文件**（文档宣称支持 4.4+，代码不符）。缺这些：

| 缺失头文件 | 4.19 对应物 | 建议 shim 内容 |
|---|---|---|
| `linux/pgtable.h` | `asm/pgtable.h` | `#include <asm/pgtable.h>` |
| `linux/minmax.h` | `linux/kernel.h` | `#include <linux/kernel.h>` |
| `linux/hex.h` | `linux/kernel.h` | `#include <linux/kernel.h>` |
| `linux/kstrtox.h` | `linux/kernel.h` | `#include <linux/kernel.h>` |
| `linux/unaligned.h` | `asm/unaligned.h` | `#include <asm/unaligned.h>` |
| `linux/lsm_count.h` | 6.x 新增 | 需看 `susfs/lsm_hook.c` 的用法再定 |
| `linux/static_call*.h` | 5.10+ | 仅 `susfs/lsm_hook.c` 用，**我们有 `KSU_LSM_SECURITY_HOOKS` 未开，可能不编译** |

放的位置：`/root/src/dby-net/include/linux/`

**报错起点**：`drivers/kernelsu/feature/sucompat.c:8: fatal error: 'linux/pgtable.h' file not found`

日志：`/root/build_next2.log`（第 78467 行）

---

## 四、编译命令（照抄）

```bash
cd /root/src/dby-net
export PATH=/usr/lib/llvm-11/bin:$PATH
# 清理 vendor 密钥（必须先做，否则 certs 编译失败）
python3 - <<'PY'
p='.config'; s=open(p).read().split('\n')
for i,l in enumerate(s):
    if l.startswith('CONFIG_SYSTEM_TRUSTED_KEYS='): s[i]='CONFIG_SYSTEM_TRUSTED_KEYS=""'
    if l.startswith('CONFIG_MODULE_SIG_KEY='):    s[i]='CONFIG_MODULE_SIG_KEY=""'
open(p,'w').write('\n'.join(s))
PY
make ARCH=arm64 CC=clang-11 HOSTCC=gcc CROSS_COMPILE=aarch64-linux-gnu- \
  LD="aarch64-linux-gnu-ld --noinhibit-exec" AR=aarch64-linux-gnu-ar NM=aarch64-linux-gnu-nm \
  OBJCOPY=aarch64-linux-gnu-objcopy OBJDUMP=aarch64-linux-gnu-objdump STRIP=aarch64-linux-gnu-strip \
  KCFLAGS="-Wno-error -fno-builtin-wcslen -Wno-unknown-warning-option" \
  -j12 Image.gz
```

全量编译约 **25 分钟**，增量（只改 KSU）约 **3-5 分钟**。

---

## 五、打包 boot.img 的方法（已验证正确）

用 WQSQW 镜像的 ramdisk + dtb，只换内核：

```bash
cd /root/work
# 组件已解出：/root/work/gki_unpack/{ramdisk,dtb}
MK=/mnt/d/kernel_work/KernelSU-matepad11/tools/vendor/mkbootimg/mkbootimg.py
CMDLINE="earlycon=msm_geni_serial,0xa90000 androidboot.hardware=qcom androidboot.console=ttyMSM0 androidboot.memcg=1 lpm_levels.sleep_disabled=1 video=vfb:640x400,bpp=32,memsize=3072000 msm_rtb.filter=0x237 service_locator.enable=1 androidboot.usbcontroller=a600000.dwc3 swiotlb=2048 loop.max_part=7 cgroup.memory=nokmem,nosocket reboot=panic_warm androidboot.selinux=enforce unmovable_isolate1=2:256M,3:312M,4:348M buildvariant=user"
python3 "$MK" --kernel /root/src/dby-net/arch/arm64/boot/Image.gz \
  --ramdisk /root/work/gki_unpack/ramdisk --dtb /root/work/gki_unpack/dtb \
  --cmdline "$CMDLINE" --base 0x0 --kernel_offset 0x00008000 --ramdisk_offset 0x02000000 \
  --tags_offset 0x00000100 --dtb_offset 0x01f00000 --pagesize 4096 --header_version 2 \
  --os_version 11.0.0 --os_patch_level 2020-11 -o /root/work/out.img
cp /mnt/d/kernel_work/boot_backup/boot_gki_builtin.img /root/work/boot_x.img
dd if=/root/work/out.img of=/root/work/boot_x.img conv=notrunc status=none
```

**验证方法**：用 `unpack_bootimg.py` 解回来，比对 kernel/ramdisk/dtb 的 sha256 是否和原件一致。

---

## 六、镜像清单（回滚用）

| 文件 | 说明 | 校验 |
|---|---|---|
| `D:\kernel_work\boot_backup\boot_gki_builtin.img` | ⭐ **能开机 + 内建 KSU + SUSFS**（当前设备在跑这个） | md5 `00c8ecbe697329f10d924f26198f17ed` |
| `D:\kernel_work\boot_backup\boot_lkm_working.img` | LKM 模式（能开机，备用） | md5 `e2a86f468bbd6c128ee2c4660a0c996f` |
| `D:\kernel_work\boot_backup\boot_selfbuild.img` | 自编 + KSU（**卡第一屏**） | sha256 `ff0b1275…` |
| `D:\kernel_work\boot_backup\boot_noksu.img` | 自编 + 无 KSU（**能开机**） | sha256 `3440e1d4…` |
| `D:\MatePad11工具箱v3.1\images\...\boot.img` | 原厂 4.2 | md5 `be3cf529e691d5b0cdaeb2e7cd3f1492` |

---

## 七、刷机 / 救砖

```powershell
# 刷（设备在 fastboot）
D:\MatePad11工具箱v3.1\assets\tools\fastboot.exe flash boot <镜像路径>
fastboot reboot
```

**救命通道（今天新发现）**：`eRecovery` 里的 adb 是 **root**（`uid=0`，能读写 block 设备）。变砖时：

```
1. 进 eRecovery（反复重启会自动进）
2. adb devices → 能看到 recovery
3. adb reboot bootloader  → 进 fastboot → 刷回
```

⚠️ 注意：recovery 里 `boot` 指向 `sde9`，Android 里是 `sde11`，**空间编号不同**，直接 dd 前必须先核对 GPT。

---

## 八、设备当前状态（收工时）

```
系统   : HarmonyOS 4.2.0.208(C00E100)
内核   : 4.19.157-perf+（WQSQW 内建 KSU 版，uname 已伪装成原厂）
root   : ✅ uid=0, context=u:r:ksu:s0
SUSFS  : ✅ 工作（春秋 Tampered kernel 已不再报）
模块   : susfs4ksu（今天新装）、zygisksu、zygisk_lsposed、oh_my_keymint 等
```

---

## 九、待办

- [ ] **第一优先**：补 6 个兼容头文件 → 重编 KSU-Next → 刷机测试
- [ ] 若 KSU-Next 成功：尝试启用 SUSFS（需 susfs4ksu 的内核补丁）
- [ ] 若 KSU-Next 仍失败：考虑回退到 tiann KernelSU + 修复那份 4.19 补丁
- [ ] Nova：确认 4.19 可行性后再谈（工作量大，不着急）

---

## 十、参考

- KernelSU-Next 仓库：https://github.com/KernelSU-Next/KernelSU-Next
- 我们的 KSU-Next 版本：v3.4.2（2026-10-13 发布）
- 管理器 APK（备用）：`KernelSU_Next_v3.4.2_33355-release.apk`（需从 release 下载）
- SUSFS 模块：`D:\kernel_work\susfs_module.zip`


---

## 2026-12-19 续

### 现状：KSU-Next 移植只剩 SELinux 层

- 补上了 allowlist.c 缺失的 `#include <linux/version.h>` / `<linux/sched/task.h>` 和 `ksu_strscpy_pad`（上次补丁锚点不存在没插进去）。
- 重新编译（`/root/build_next9.log`）：**42 个错误，全部在 SELinux 三个文件**：

```
selinux/rules.c    ~20  selinux_state.policy / policy_mutex / struct selinux_policy
selinux/sepolicy.c ~18  type_val_to_struct、filename_trans_key/datum、policydb_filenametr_search
selinux/selinux.c    2  selinux_cred()
```

### 可用的参考：CoWave 4.19 补丁（ksu331）已经解决过同样问题

`/root/ksu331/kernel/selinux/`（tiann KSU 的 4.19 版，已编译通过）里：
- `apply_kernelsu_rules()` 改成直接原地改写 `selinux_state.ss->policydb`，
  用 `write_lock_irq(&ss->policy_rwlock)` 独占；
- 快照用 `ksu_dup_sepolicy_backup(db, ss->latest_granting)`；
- 整套 rules.c / sepolicy.c / selinux.c 都是 4.19 API。

### 两条路（待选）

- **A. 继续 KSU-Next**：把 CoWave 的 4.19 SELinux 写法搬过来改 rules.c/sepolicy.c/selinux.c（1-3 小时，后续可能还有链接错误）。
- **B. 回到 tiann KSU 4.19（CoWave 补丁）**：已经能编（53,219,344 B），问题只是刷入卡第一屏。
  二分法：把 `apply_kernelsu_rules()` 桩掉再编一次 → 能开机就说明 SELinux 规则注入是崩溃点。

### 文档状态

- 构建日志最新：`/root/build_next9.log`
- 上次成功试过能开机的：`boot_noksu.img`（无 KSU，53,217,296 B）
- 刷机测试需要平板连电脑（fastboot）


---

## 2026-12-20 00:30 收尾（Nova 4.19 移植）

### 当前进展
- Nova 已能编译（0 error），boot_nova.img / boot_nova_b*.img 等镜像都在 D:\kernel_work\boot_backup\
- 二分定位到崩溃原因：`phys_from_virt()` 在 4.19 arm64 页表遍历失败（无 pmd_leaf；pmd_bad() 对 2MB block mapping 返回 true）
  → 已修：patch_memory.c 里 4.19 分支先判断 pud_sect()/pmd_sect()
  → 修后 /proc/ksu_syscall_dbg 显示 match=1, patch_ret=0
- #19 版本（handler 真重定向 + dispatcher 绕过 hook fn）可开机
- 去掉 dispatcher 绕过后链接出现 3 个 4.19 没有的符号（被 --noinhibit-exec 掩盖）：
  - seccomp_filter_release (policy/app_profile.c:125)
  - path_mount (infra/su_mount_ns.c:128)
  - path_umount (feature/kernel_umount.c:48)
  → #20 Image.gz 不可用（未定义符号），需先修这三个

### 当前源码状态（/root/src/nova-kernel，含调试改动）
- core/init.c: dmesg_restrict=0；setenforce(false)（BISECT_SELINUX_PERMISSIVE）
- hook/syscall_hook_manager.c: handler 里有 setenforce(false)（BISECT_FORCE_PERMISSIVE）每次 syscall 强制 permissive
- hook/arm64/syscall_hook.c: /proc/ksu_syscall_dbg 调试 proc（0444）；ksu_dbg_patch_ret 记录
- selinux_hide.c 整体 #if >=5.10 关掉（4.19 空桩）
- physical patch fix 已在 patch_memory.c

### 需清理（最终版前）
- setenforce(false)、dmesg_restrict=0、/proc/ksu_syscall_dbg

### 刷机注意
- fastboot 偶尔报 "Requested download size is more than max allowed"：重试即可（先 adb reboot bootloader → getvar max-download-size / partition-size:boot / product → flash）
- 回滚镜像: D:\kernel_work\boot_backup\boot_gki_builtin.img (md5 00c8ecbe697329f10d924f26198f17ed)
- eRecovery 有 root adb；可 adb reboot bootloader 后用 fastboot 刷回

---

## 2026-12-25 收尾：Zygsik Next 加载失败根因 + 清理调试代码出 #33 正式版

### 1) Zygisk Next "Last injection failed! / Module files corrupted" 根因

- Zygisk Next 1.5.3 启动时 (`post-fs-data.sh` -> `zygiskd daemon`) 会遍历模块目录做完整性校验 `verify1`。
- 12-20 调试 sepolicy 时把原版文件改名成 `sepolicy.rule.bak` 留在 `/data/adb/modules/zygisksu/` → 模块目录里多了一个清单外文件 → `verify1 failed` → `❌ Module files corrupted`。
- 之后 `/data/adb/zygisksu/.injecting` 残留 → `❌ Last injection failed!` → `last failure detected, abort!`。
- **修复**：把 `sepolicy.rule.bak` 移出模块目录（现在在 `/data/local/tmp/zygisksu_sepolicy.rule.bak`，别放回去）；删 `.injecting`、`.abort_msg`；把 `module.prop.orig` 拷回 `module.prop`；重启。
- 重启后 logcat：`** inject success for 1025` / `1026`，`zygote 1025 hook status: 3`，`znctl status`：`inject_state:1`、`zygote_states:3`，module.prop 描述变为 `[✅arkinit, ✅zygote, ✅zygote_secondary, Root: ✅KernelSU (30000), UM, AM, ZL]`；LSPosed 2.2.3 (7982) 显示已激活。
- 排查方法备忘：`ftrace kprobe` 挂在 `do_filp_open`，参数 `name=+0(+0(%x1)):string`，filter `comm == "zn-daemon"`，可看进程打开的文件（写在 /sys/kernel/debug/tracing）。用 `znctl status`、`/data/adb/ksu/log/logcat.log` 看日志（比 klog 省事）。
- `.injecting` 机制：verify1 阶段会创建 `.injecting`；verify1 失败退出会留下它；下次启动见它就 `Last injection failed!` 并删除它。

### 2) 清理调试代码（#33）

- 删掉 `drivers/kernelsu/core/klog_persist.c`、`core/klog_persist.o`、`core/.klog_persist.o.cmd`；
- `drivers/kernelsu/Kbuild` 去掉 `kernelsu-objs += core/klog_persist.o`；
- `core/init.c` 去掉 `ksu_klog_persist_start()` 调用；
- `drivers/kernelsu/hook/syscall_hook_manager.c` 去掉 `#ifndef KSU_TEST_NO_SYSCALL_HOOKS` 包裹（保留 syscall 注册本体）；
- `kernel/printk/printk.c` 去掉 `extern void ksu_klog_add(...)` 与 `ksu_klog_add(text, text_len);` 调用；
- 备份在 `/root/work/debug_removed_backup/`。
- 清理后 `System.map` 中 ksu_klog/ksu_test 符号 0 个。

### 3) 重新编译 #33（注意命令的引号问题）

- 直接 `wsl.exe bash -lc '... make ... KCFLAGS="..."'` 会把双引号弄坏，KCFLAGS 不生效 → techpack/lcdkit 的 `-Wno-unused-but-set-variable` 报 unknown warning option (-Werror)。
- **要写脚本文件再 `wsl.exe bash /mnt/d/kernel_work/zn/build43.sh`**。脚本里：
  ```bash
  cd /root/src/dby-net
  make ARCH=arm64 CC=clang-11 CROSS_COMPILE=aarch64-linux-gnu- \
       KCFLAGS="-Wno-error -Wno-unknown-warning-option" -j12 Image.gz > /root/build_nova43.log 2>&1
  ```
- 结果：`Linux version 4.19.157-perf ... #33 SMP PREEMPT Fri Dec 25 13:24:07 UTC 2026`，Image.gz 21910901 B。
- pack：`bash /root/work/pack.sh /root/src/dby-net/arch/arm64/boot/Image.gz /root/work/boot_nova_clean33.img`
  然后 `cp` 到 `/mnt/d/kernel_work/boot_backup/boot_nova_clean33.img` 与 `/mnt/d/kernel_work/boot_nova_clean33.img`。
  sha256: `901c77134557f1d9f01e4b9ee09c58406852a7da88017c4a5024de954f27601c`
- fastboot flash boot 成功 → 重启验证：`uname` #33、Enforcing、`su -c id` 为 u:r:ksu:s0、`znctl status` inject_state:1 / zygote_states:3 / modules64:1,zygisk_lsposed。
- 已删除设备上 388MB 的 `/data/local/tmp/ksu_klog2.txt` 和旧的 `ksu_klog.txt`，以及 trace 临时脚本；`/data/local/tmp/zygisksu_sepolicy.rule.bak` 保留作备份。

### 4) 当前最终状态

- 设备运行 **#33（干净正式版，无 klog 持久化 / 无自动 unlink disable 的调试代码）**，boot 镜像 `boot_nova_clean33.img`。
- Zygisk Next 1.5.3-880 正常，zygote/zygote_secondary/arkinit 全部注入成功，LSPosed 已激活。
- 之前两个 sepolicy cmd 失败（#3 `zygote zygote capability sys_chroot`、#4 `zygote nsfs file open read`——`target type nsfs does not exist`）依旧存在但无害。
- 调试版 #32 的 boot 镜像仍在 `boot_backup/boot_nova_seqfix2.img`，回滚可用 `boot_gki_builtin.img`。

---
## 2026-12-25 晚：用 git 存档

- `/root/src/dby-net`（主内核树）已 `git init`，commit `a9c40249ed83f53abbd7e833cbaf99aeedf2f459`（86,415 files）。
  `.gitignore` 补了构建产物：vmlinux / Image* / System.map / arch/*/include/generated / scripts 下生成文件等（原有 *.o *.a *.cmd *.d 等）。
- `/root/src/nova-kernel`（KSU 驱动）已 `git init`，commit `3991ec945972801f5d17fc4a99503aea2c465e16`（195 files）。
- Windows 侧仓库 `D:\kernel_work\nova-worklog`（git + git-lfs）：README、NEXT_SESSION.md、NOVA_PORT_ASSESSMENT.md、scripts（build43.sh / pack.sh）、artifacts（boot_nova_clean33.img、Image_nova_clean33(.gz)、SHA256SUMS.txt）。commit `002d562`（amend 前 `fd37660`）。
- `nova-worklog\git-backup\`：dby-net.bundle（231MB，git bundle --all，完整历史）、nova-kernel.bundle（265KB），可 `git clone <bundle> <dir>` 还原；该目录被 worklog 的 .gitignore 忽略。
- 重新编译仍按前面 #33 的脚本（build43.sh）。刷机镜像 boot_nova_clean33.img 在 worklog\artifacts 与 boot_backup 各有一份。

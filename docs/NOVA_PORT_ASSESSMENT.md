# SukiSU-Nova → Linux 4.19 移植评估

> 设备：HUAWEI DBY-W09 (MatePad 11 2021) / HarmonyOS 4.2.0.208(C00E100) / Linux 4.19.157-perf+
> 评估日期：2026-11-27
> 方法：**真实编译**（非静态猜测），WSL2 Ubuntu 22.04 + clang 11.1.0 + 4.19.157 内核源码树
> 结论：**可移植，但工作量是"重写 SELinux 层"，非小修小补**

---

## 一、评估环境（已就绪）

| 项 | 值 |
|---|---|
| 构建机 | WSL2 Ubuntu 22.04（装在 `E:\WSL\Ubuntu`，不占 C 盘） |
| 内核 | 5.10.16.3-microsoft-standard-WSL2 |
| 工具链 | clang 11.1.0 + gcc 11.4 + binutils-aarch64 |
| 内核源码 | `/root/src/dby-w09-4.0-master`（4.19.157，来自 robyy10/dby-w09-4.0） |
| 配置 | CoWave defconfig（4.2 原厂配置 + 33 项可 root 改动） |
| 内核补丁 | CoWave 的 0001/0002/0003/0006 已应用；0005 部分；0007 未应用 |
| Nova 源码 | `/root/nova-kernel-lf`（CRLF 已转 LF，uapi 已修） |

---

## 二、代码规模对比

| | 文件数 | 行数 |
|---|---|---|
| SukiSU-Nova（kernel/） | 172 | **27,556** |
| KernelSU v3.3.1（kernel/） | 81 | 13,879 |

**Nova 是 KernelSU 的 2 倍大**，多了 `extension/`（KPM）、`preinit/`、`policy/` 等模块。

### 文件结构同源

CoWave 4.19 兼容补丁涉及的 19 个文件，Nova 中 **19/19 全部存在且路径完全相同**：

```
core/init.c                     feature/selinux_hide.c     feature/sucompat.c
hook/arm64/patch_memory.c       hook/arm64/syscall_hook.c  include/klog.h
include/ksu.h                   infra/file_wrapper.c       infra/seccomp_cache.c
infra/su_mount_ns.c             manager/pkg_observer.c     manager/throne_tracker.c
policy/allowlist.c              policy/app_profile.c       selinux/rules.c
selinux/sepolicy.c              selinux/sepolicy.h         sulog/event.c
supercall/dispatch.c
```

**含义：改动可以逐文件对照移植，不需要从零 design。**

---

## 三、编译结果

### 3.1 已解决的集成障碍（非 4.19 问题）

| 问题 | 原因 | 处理 |
|---|---|---|
| `fatal error: uapi/app_profile.h not found` | Windows 克隆把 `kernel/include/uapi` 符号链接写成了 10 字节文本文件（内容 `../../uapi`） | 用真实 `uapi/` 目录替换 |
| `-- KernelSU: ./usr/include not found, preinit disabled` | 需要 `CONFIG_HEADERS_INSTALL` 生成的 uapi 头 | 可接受（preinit 功能被禁用） |
| 13 个华为 Kconfig 是 CRLF | 仓库本身如此 | 批量转 LF |
| `scripts/gcc-wrapper.py` 是 Python 2 语法 | 4.19 遗留脚本 | 命令行显式传 `CC=` 绕过 |
| `python` 命令不存在 | Ubuntu 22.04 只有 python3 | 建软链 |
| `-Wno-unused-but-set-variable` 未知参数 | GCC 专属 flag + clang 的 `-Werror` | 加 `-Wno-unknown-warning-option` |

### 3.2 Nova 特有错误：**88 个，涉及 15 个文件，成功编译的 .o 为 0**

| 错误类别 | 数量 | 涉及文件 | 性质 |
|---|---|---|---|
| **SELinux 5.7+ 结构体 API** | **57** | `selinux/sepolicy.c`(19)<br>`selinux/rules.c`(19)<br>`feature/selinux_hide.c`(19) | 🔴 核心阻塞 |
| seccomp 5.0+ 字段 | 7 | `infra/seccomp_cache.c`(3) 等 | 🟡 中等 |
| VFS `file_operations` 5.x | 8 | `infra/file_wrapper.c`(11 中含) | 🟡 中等 |
| 缺少头文件/宏 | 7 | 多处 | 🟢 简单 |
| fsnotify / clocksource | 2 | `infra/file_wrapper.c` 等 | 🟢 简单 |
| 其它类型不匹配 | 7 | `supercall/dispatch.c` 等 | 🟡 中等 |

### 3.3 SELinux 明细（最大的一块）

```
19  incomplete definition of type 'struct selinux_policy'
10  no member named 'policy' in 'struct selinux_state'
 5  no member named 'type_val_to_struct' in 'struct policydb'
 4  no member named 'status_lock' in 'struct selinux_state'
 3  incomplete definition of type 'struct filename_trans_key'
 2  no member named 'stypes' in 'struct filename_trans_datum'
 2  no member named 'status_page' in 'struct selinux_state'
 2  no member named 'next' in 'struct filename_trans_datum'
 2  assigning to 'struct selinux_policy *' from incompatible type 'void'
 2  assigning to 'struct flex_array' from incompatible type 'struct avtab_node *'
 1  no member named 'policy_mutex' in 'struct selinux_state'
 1  no member named 'compat_filename_trans_count' in 'struct policydb'
 1  use of undeclared identifier 'filenametr_key_params'
 1  ...
```

**根因：** 5.7 引入了 `struct selinux_policy` 间接层和 `selinux_state->policy` 指针；4.19 的 `selinux_state` 是扁平结构（直接持有 `ss`、`policydb`）。Nova 的策略注入/隐藏代码**完全按 5.7+ 的结构写**，在 4.19 上无法编译，也无法直接改结构体（那会破坏内核 ABI）。

CoWave 的补丁对这 3 个文件的改动正是这块 —— 他们为 KernelSU 逐一写 `#if LINUX_VERSION_CODE < KERNEL_VERSION(5,7,0)` 分支。**Nova 这 3 个文件更大更复杂（selinux_hide.c 1563 行、sepolicy.c 1034 行），需要重写等量分支。**

### 3.4 另一个独立问题：qcacld（WiFi）编译失败

```
184  fatal error: 'qdf_types.h' file not found
 35  fatal error: 'wlan_cmn.h' file not found
```
这与 Nova 无关，是 robyy10 树的 out-of-tree include 路径问题。
**解法已知**：yunsmall 的 `tools/setup_kernel_source.py` 里 4 个 patch 就是修这个（`WLAN_ROOT := $(srctree)/drivers/qcacld` 等）。

---

## 四、工作量估计

| 阶段 | 内容 | 估计 |
|---|---|---|
| A. 环境 | 已完成 | ✅ 0 |
| B. 集成修正 | uapi、CRLF、qcacld 路径、`MODULE_IMPORT_NS` 等宏 | 1–2 天 |
| C. SELinux 层 | 3 个文件、57 个错误的 4.19 分支改写 | **1–2 周** |
| D. seccomp / VFS / 其它 | 约 24 个错误 | 2–4 天 |
| E. 编译通过 → 首次启动 | 链接、Image 生成、boot 重打包 | 1–3 天 |
| F. 运行期调试 | SELinux 策略格式、avtab、运行时挂载 | **未知，风险最高** |

**总估计：3–5 周**（不含 F 阶段的不可控风险）

### 风险点

1. **SELinux 策略二进制格式**：4.19 与 5.x 的 policydb 布局不同。即使编译通过，Nova 的 `ksud sepolicy patch`、`selinux_hide` 等运行时功能仍可能失败或导致内核 panic。
2. **无先例**：KernelSU 有 4.19 兼容补丁（4037 行，19 文件，CoWave 实机验证过）；Nova 没有，且是 2 倍体量。
3. **变砖方式**：boot 分区刷坏可回滚（原厂 boot.img md5 `be3cf529e691d5b0cdaeb2e7cd3f1492` 已备份），但反复刷写有风险。
4. **KPM 功能**（`extension/`）依赖 5.10+ 的某些机制，4.19 上可能需要整体砍掉。

---

## 五、结论与建议

**结论：技术上可行，但不是"移植几个宏"级别。核心工作量在 SELinux 层（57 个错误 / 3 个文件），需要按 4.19 的扁平 selinux_state 结构重写 Nova 的策略操作代码。**

**建议路线（C）：**

1. **先用 CoWave 的 KernelSU 方案跑通全链路**（1–2 天）
   - 验证：工具链、boot 重打包、fastboot 刷写、内建 root 是否启动
   - 产出：一个**可用的内建 root**，平板恢复正常使用
   - 价值：把"流程风险"和"移植风险"解耦

2. **再把 Nova 作为独立项目推进**
   - 从 SELinux 层开始（影响面最大）
   - 每完成一个文件，用 `make drivers/` 验证
   - 编译通过后先在**不刷机**的前提下检查 Image 结构（尺寸、版本串、`ARMd` 魔数）

**如果你只想二选一：选 KernelSU。** Nova 的额外功能（KPM、更细的策略控制）在 4.19 上的收益远小于风险。

---

## 六、快速复现命令

```powershell
# 进入 WSL
wsl -d Ubuntu-22.04

# 编译
cd /root/src/dby-w09-4.0-master
export PATH=/usr/lib/llvm-11/bin:$PATH
make ARCH=arm64 CC=clang-11 HOSTCC=gcc CROSS_COMPILE=aarch64-linux-gnu- \
  LD=aarch64-linux-gnu-ld AR=aarch64-linux-gnu-ar NM=aarch64-linux-gnu-nm \
  OBJCOPY=aarch64-linux-gnu-objcopy OBJDUMP=aarch64-linux-gnu-objdump STRIP=aarch64-linux-gnu-strip \
  KCFLAGS="-Wno-error=strict-prototypes -Wno-error=implicit-function-declaration -Wno-unknown-warning-option" \
  -j12 Image.gz
```

产物：`arch/arm64/boot/Image.gz`

---

## 七、关键文件位置

| 内容 | 路径 |
|---|---|
| 内核源码（WSL 内） | `/root/src/dby-w09-4.0-master` |
| Nova 源码（LF 修正后） | `/root/nova-kernel-lf` |
| 内核源码（Windows 备份） | `D:\kernel_work\dby-w09-4.0-master` |
| CoWave 补丁 + 脚本 | `D:\kernel_work\KernelSU-matepad11` |
| 4.2 精确配置 | `D:\QQ\config_STOCK.txt` |
| 原厂 boot（救砖） | `D:\MatePad11工具箱v3.1\images\DBY_W09_HarmonyOS_4.2_By_MuxMu\dbyw09_harmonyos4.2\images\boot.img` |
| 当前可回滚 boot | `D:\MatePad11工具箱v3.1\download\root\KernelSU_LKM\ksu_boot_lkm.img` |
| 编译日志 | `/root/build3.log`、`/root/nova_drv.log` |

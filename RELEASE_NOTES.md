# Nova 4.19.157 port — kernel #33 (boot image)

Final clean build of the SukiSU-Nova (KernelSU-Next) 4.19 port for **Huawei MatePad 11 (DBY-W09)**.

- `uname`: `4.19.157-perf #33 SMP PREEMPT Fri Dec 25 13:24:07 UTC 2026 aarch64`
- SELinux Enforcing, `su` works (`u:r:ksu:s0`)
- Zygisk Next 1.5.3-880: `inject_state:1`, zygote / zygote_secondary / arkinit injected
- LSPosed 2.2.3 (7982) active
- No debug leftovers (klog persistence / auto-unlink helper removed)

## Files

| file | sha256 |
|---|---|
| `boot_nova_clean33.img` | `901c77134557f1d9f01e4b9ee09c58406852a7da88017c4a5024de954f27601c` |
| `Image_nova_clean33.gz` | `f3dc8f5fcd51c4a021af847579e75b596323cb5d87481fb9e2cb6ff7715a6efa` |

`boot_nova_clean33.img` is a 96 MiB boot partition image (stock ramdisk/dtb + the new kernel).
`Image_nova_clean33.gz` is the raw kernel image from the build.

## Flash

```
adb reboot bootloader
fastboot getvar partition-size:boot      # 0x6000000 (96 MiB)
fastboot flash boot boot_nova_clean33.img
fastboot reboot
```

**Back up your original boot partition first.** Use at your own risk.

## Notes

- Source, build scripts and porting notes: https://github.com/Spontaneous-cn/nova-4.19.157-port
- Build from source: `kernel/` + `kernelsu/` (see README).
- Zygisk Next 1.5.3 checks every file in its module directory (`verify1`). Do not leave any extra files
  (e.g. a `sepolicy.rule.bak`) in `/data/adb/modules/zygisksu/`, or it will abort with
  `Module files corrupted` / `Last injection failed!`.
- The boot image includes vendor ramdisk/dtb from the stock boot image; only use it with the matching
  device/firmware.

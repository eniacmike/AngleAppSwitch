# Changelog

## v1.1.5

### 防卡开机架构升级与卸载自动还原

* **全局 ANGLE 改用 `resetprop -n` 纯内存注入（新增 `post-fs-data.sh`）**：
  * 切换「全局默认：ANGLE」时不再将 `persist.graphics.egl=angle` 落盘写入 `/data/property/persistent_properties`，改由 `post-fs-data.sh` 在 `SurfaceFlinger` 与 `Zygote` 启动前仅注入内存属性区。
  * 即使设备不兼容全局 ANGLE 导致卡开机，通过**按键安全模式**、**管理器禁用模块**、**支持解密的 Recovery 删除模块目录**或**卸载模块**均可立即退回厂商原生驱动（尤其解决高版本 Android 类原生 Recovery 无法解密 FBE v2 `/data` 时的救砖难题）。
  * 首次升级或开机时自动兼容并无感迁移旧版本（`v1.1.4`）及第三方 ANGLE 库模块落盘的 `persist.graphics.egl` 状态。
* **完善卸载脚本 `uninstall.sh`（自动还原原生驱动并清理系统设置）**：
  * 在阻塞式 `post-fs-data` 阶段直接调用 `resetprop -p -d persist.graphics.egl` 与 `resetprop -d` 清除全局 ANGLE 属性（避免调用 `setprop` 导致 `init` 死锁，仅在已完整开机且无 `resetprop` 时兜底 `setprop`），同时兼容 KernelSU / ReSukiSU / APatch / Magisk 路径。
  * 删除 `/data/adb/angle_app_switch/` 配置目录，并通过脱离标准流与模块目录（`cd /`）的后台子进程等待 `sys.boot_completed=1` 后自动清理 `Settings.Global` 中的 `angle_gl_driver_selection_pkgs`、`angle_gl_driver_selection_values` 与 `angle_gl_driver_all_angle`。
* **`/data/property/persistent_properties` 权限保护**：
  * 每次调用 `resetprop -p -d` 后自动执行 `chown 0:0`、`chmod 0600` 与 `restorecon`，规避部分旧版 `ksud`（`resetprop-rs`）在 `umask 0` 下重写文件导致权限变宽、进而被 `init` 忽略全部 `persist.*` 属性的问题。
* **文档与构建**：
  * 重写整理 `README.md`（补充防卡开机原理、按键安全模式手法、类原生 Recovery 注意事项与第三方库协作 FAQ），新增 `CHANGELOG.md` 并接入 `update.json` 在线更新日志。

---

## v1.1.4

* 按切换方向精准区分重启提示：
  * **原生开机 → 切「全局 ANGLE」**：新启动或重开的「跟随全局」应用通常可直接走 ANGLE，提示调整为 `ANGLE（新开生效·建议重启）`。
  * **ANGLE 开机 → 切「全局原生」**：保留 `原生驱动（待重启生效）` 与 `跟随全局 (待重启)` 提示，明确需重启 1 次统一生效。

---

## v1.1.3

* `boot_sync` 以实时 `persist.graphics.egl` 为准，避免覆盖第三方 ANGLE 库模块的外部切换状态。
* 新增 `boot-completed.sh` 供 KernelSU / APatch 开机完成后更快同步状态，移除易混淆的 `action.sh`。

---

## v1.1.2

* 优化全局/单应用按钮交互文案，新增基于 `zygote64` 预加载状态的待重启检测。
* 改进 `/proc/<pid>/maps` 双映射（ANGLE + 原生同时存在）判定准确度，新增当前默认桌面自动置顶与徽章。

---

## v1.1.0

* 新增显卡型号、原厂 OpenGL ES / Vulkan 版本解码（`cmd gpu vkjson` 按开机会话缓存）与基于 `/proc/<pid>/maps` 的实时驱动检测（支持同 UID 子进程与 Mesa Turnip 版本识别）。

---

## v1.0.2

* 首个公开发布版本：基于 KernelSU WebUI 逐应用切换 ANGLE / 原生 OpenGL ES 驱动，支持自动强停与卸载残留规则清理。

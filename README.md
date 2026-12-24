# ANGLE Per-App Switch (ANGLE 单应用开关)

一个超轻量（< 20 KB）、零 Hook、不注入任何二进制 `.so` 的 **KernelSU / APatch** 模块，通过内置 **WebUI** 逐应用切换 **ANGLE（OpenGL ES → Vulkan）** 与 **厂商原生 OpenGL ES 驱动**：

* **单应用规则**：免重启，强停并重新打开目标应用即生效；
* **全局默认策略**：一键切换「全局原生 / 全局 ANGLE」，并自动检测本次开机的实际生效状态，按需提示重启。

可**独立运行**（直接调用系统内置 ANGLE 库），也可与**第三方 ANGLE 库模块**配合使用（第三方库模块更新替换 `.so` 时，本模块的单应用规则独立保存、不受影响）。

---

## 为什么需要这个模块？

1. **全局开启 ANGLE 会让部分应用闪退**
   * 全局开启 `persist.graphics.egl=angle` 后，依赖厂商原生 **OpenCL-GL 互操作**的应用可能直接崩溃。例如 **Google AI Edge Gallery** 本地大模型 GPU 推理时，`CreateCLGLContext` 会把 ANGLE 的 EGL 句柄传给高通原生 `libOpenCL.so`，触发 `SIGSEGV`。部分相机、视频类应用也存在兼容问题。
   * 系统设置里的「显卡驱动程序偏好设置」修改的是 `updatable_driver_*`，**不会**写入 `angle_gl_driver_selection_*`，无法用来单独让某个应用退出 ANGLE。
2. **不想动用重型驱动注入工具**
   * 本模块只读写 Android 原生的 `Settings.Global` 与 `persist.graphics.egl`：不修改 APK、不使用 Zygisk 或 PLT/GOT Hook、不挂载替换系统驱动文件。
3. **清理卸载残留规则**
   * Android 卸载应用后不会清除 `angle_gl_driver_selection_pkgs` 中的对应条目，本模块可识别已卸载应用的残留规则并一键清理。

---

## 核心特性

* **全离线 WebUI**：在 KernelSU / KernelSU-Next / APatch 管理器中点击「打开」即可使用，自动适配深色/浅色模式，无任何外部 CDN 依赖。
* **全局默认策略 + 开机状态检测**：
  * **全局默认：原生驱动（推荐）**：不设任何规则即全局走原生，只需为指定游戏/应用设置 `单独 ANGLE`。
  * **全局默认：ANGLE**：不设任何规则即全局走 ANGLE，只需为不兼容的应用（如 Edge Gallery、相机等）设置 `单独原生`。
  * 自动比对 `zygote64` 本次开机预加载的驱动与当前全局策略，按切换方向给出提示（见下方[「全局切换何时生效」](#全局切换何时生效)）。
* **直观的动态按钮 + 当前桌面置顶**：默认按钮实时显示实际去向（`跟随全局 (原生)` / `跟随全局 (ANGLE)` / `跟随全局 (待重启)`）；通过标准 `HOME` Intent 自动识别当前默认桌面，加上 `当前桌面` 徽章置顶显示。
* **单应用免重启生效**：切换 `跟随全局` / `单独 ANGLE` / `单独原生` 时可选自动 `am force-stop` 目标应用，重新打开即生效。
* **显卡与驱动规格展示**：自动显示 GPU 型号、系统原厂 OpenGL ES / Vulkan 版本（如 `Vulkan 1.1.128`）及系统 Vulkan Loader 上限（通过 `cmd gpu vkjson` 解码，按开机会话缓存）。
* **实时驱动检测**：每个应用旁的 **「检测」** 按钮直接读取运行中进程（含同 UID 子进程）的 `/proc/<pid>/maps`，结合 `zygote64` 预加载状态排除残留映射干扰，显示当前实际使用的是 ANGLE 转译、原厂 OpenGL ES / Vulkan，还是应用自带的 Mesa Turnip 驱动（并显示 Mesa 版本）。
* **配置独立保存**：规则保存在 `/data/adb/angle_app_switch/`，更换或升级 ANGLE 库模块不会重置你的应用规则。

---

## 全局切换何时生效

单应用规则始终免重启生效；**全局默认策略**的生效时机取决于切换方向（Zygote 在开机时就已预加载了一种驱动）：

| 切换方向 | 新启动 / 重开的「跟随全局」应用 | 已在运行的进程、系统界面、SurfaceFlinger | WebUI 提示 |
| :--- | :--- | :--- | :--- |
| 原生开机 → 全局 ANGLE | 通常立即走 ANGLE（实测 Android 17） | 保持原生，重启后统一 | `ANGLE（新开生效·建议重启）` |
| ANGLE 开机 → 全局原生 | 仍走 ANGLE，**需重启** | 保持 ANGLE，重启后统一 | `原生驱动（待重启生效）` |

> 重启前如需让某个应用立即切换，直接给它设置 `单独 ANGLE` / `单独原生` 即可。

---

## 兼容性要求

| 环境 | 支持情况 |
| :--- | :--- |
| **Android 15 / 16 / 17+** | 系统 `/system/lib64/` 内置 `libEGL_angle.so` / `libGLESv2_angle.so` 时开箱即用（多数新 ROM 已内置；开发测试环境为 Android 17） |
| **Android 10 ~ 14** | 未充分测试；通常需要安装独立 ANGLE APK 并配置 `angle_debug_package`，否则系统没有可加载的 ANGLE 库 |
| **芯片平台** | 架构无关（骁龙 Adreno / 天玑 Mali & Immortalis / Tensor / Exynos 等支持 Vulkan 1.1+ 的设备） |
| **Root 管理器** | **KernelSU / KernelSU-Next / APatch**（原生支持 WebUI）；**Magisk** 需搭配 [KsuWebUIStandalone](https://github.com/5ec1cff/KsuWebUIStandalone) 或 MMRL 打开界面 |

---

## 安装与使用

1. 从 [Releases](https://github.com/eniacmike/AngleAppSwitch/releases) 下载最新的 `AngleAppSwitch-v*.zip`（或克隆仓库执行 `./build.sh` 自行构建）。
2. 在 **KernelSU / APatch** 管理器中刷入模块并**重启一次手机**（首次安装会自动导入系统中已有的 `angle_gl_driver_selection_*` 规则）。
3. 重启后在管理器模块页点击 **打开（WebUI）**：
   * 在顶部选择全局默认策略（不设任何单应用规则也能直接全局生效，生效时机见[上表](#全局切换何时生效)）；
   * 搜索目标应用，选择 **`跟随全局`** / **`单独 ANGLE`** / **`单独原生`**；
   * 打开一次目标应用后，点击右侧 **`检测`** 验证实际加载的驱动。

### 命令行接口（可选）

模块内置纯 POSIX `sh` 控制脚本 `/data/adb/modules/AngleAppSwitch/bin/angle_ctl.sh`，可在 Root 终端直接调用：

```sh
CTL=/data/adb/modules/AngleAppSwitch/bin/angle_ctl.sh

# 查看全局状态、开机实际驱动与 ANGLE 库来源
sh $CTL status

# 设置单应用驱动（angle | native | default），末尾参数 1 = 自动强停生效
sh $CTL set com.google.ai.edge.gallery native 1

# 切换全局默认策略（native | angle），生效时机见「全局切换何时生效」
sh $CTL set_global native

# 检测某应用当前实际使用的 GPU 驱动
sh $CTL check_app com.google.ai.edge.gallery

# 列出全部单应用规则 / 清理已卸载应用的残留规则 / 清空全部单应用规则
sh $CTL list_rules
sh $CTL prune
sh $CTL reset
```

### 卸载说明

卸载模块只会删除本模块的配置目录 `/data/adb/angle_app_switch/`，**不会**自动还原系统设置。如需恢复系统默认状态，请在卸载**前**：

1. 在 WebUI 点击「清空全部规则」（清除 `angle_gl_driver_selection_*`）；
2. 将全局策略切回「全局默认：原生驱动」（清除 `persist.graphics.egl`），然后重启。

---

## 常见问题

**Q：全局开了 ANGLE，为什么桌面 / 系统界面检测还是原生？**
A：它们是开机时就已启动的常驻进程，沿用的是开机时 Zygote 预加载的驱动。重启手机，或单独给桌面设置 `单独 ANGLE` 并重开即可。

**Q：顶部的 SurfaceFlinger 为什么不随单应用切换？**
A：SurfaceFlinger 是系统底层合成器，只在开机时按全局策略加载驱动，与单个应用的设置无关。

**Q：哪些应用建议保持原生？**
A：依赖厂商 OpenCL-GL 互操作的 AI / 计算类应用（如 Google AI Edge Gallery）、部分相机和视频类应用。若全局使用 ANGLE，请给它们设置 `单独原生`。

---

## 本地构建

```bash
chmod +x build.sh
./build.sh
# 产物位于 dist/AngleAppSwitch-v*.zip
```

仓库内置 GitHub Actions（[.github/workflows/release.yml](.github/workflows/release.yml)）：修改 `module.prop` 中的版本号后推送 `v*` 标签（如 `git tag vX.Y.Z && git push origin vX.Y.Z`），即可自动校验语法、打包模块 `.zip`、生成 KernelSU 在线更新所需的 `update.json` 并发布 GitHub Release。

---

## English Summary

**ANGLE Per-App Switch** is a lightweight (< 20 KB), zero-hook **KernelSU / APatch** module with a built-in offline **WebUI** for switching between **ANGLE (OpenGL ES on Vulkan)** and **vendor native OpenGL ES drivers** per app. Per-app overrides take effect after the target app restarts (no reboot needed); global policy changes are checked against the Zygote preload state, and the WebUI tells you when a reboot is required.

* Works standalone with system-bundled ANGLE libraries (common on Android 15+ ROMs), or alongside any third-party ANGLE library module without losing per-app rules.
* Prevents crashes in apps that rely on vendor OpenCL-GL interop (e.g., **Google AI Edge Gallery** LiteRT GPU inference) when global ANGLE is enabled; auto-detects and pins your current default launcher.
* Shows GPU model and vendor OpenGL ES / Vulkan versions, verifies the live driver of running apps (including child processes) via `/proc/<pid>/maps`, and cleans up leftover rules from uninstalled packages.
* Uninstalling removes only the module's own config; clear all rules and switch back to global native in the WebUI first if you want to fully restore system defaults.

## License

[MIT License](LICENSE)

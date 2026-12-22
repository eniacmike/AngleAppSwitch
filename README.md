# ANGLE Per-App Switch (ANGLE 单应用开关)

一个超轻量（< 20 KB）、零 Hook、零二进制 `.so` 注入的 **KernelSU / APatch** 模块，通过内置 **WebUI** 逐应用单独切换 **ANGLE（OpenGL ES → Vulkan）** 与 **厂商原生 OpenGL ES 驱动**；单应用规则免重启即时生效，同时支持全局默认策略与 Zygote 生效状态检测。

可**独立运行**（直接调用 Android 15+ 系统内置 ANGLE 库），也可与**第三方 ANGLE 库替换模块**无缝配合（第三方库模块更新替换 `.so` 时，本模块持久接管单应用例外规则，互不干扰）。

---

## 为什么需要这个模块？

1. **解决全局开启 ANGLE 引发的应用闪退**
   * 全局开启 `persist.graphics.egl=angle` 后，所有依赖厂商原生 **OpenCL-GL 互操作**（例如 **Google AI Edge Gallery** 本地大模型 GPU 推理在 `CreateCLGLContext` 时将 ANGLE 整数句柄传入高通原生 `libOpenCL.so` 导致 `SIGSEGV`）以及部分相机、视频类应用会直接崩溃。
   * Android 15+ 的系统设置虽保留了“显卡驱动程序偏好设置”，但它修改的是 `updatable_driver_*`，并不会写入 `angle_gl_driver_selection_*` 覆盖 ANGLE。
2. **避免重型驱动注入工具的副作用**
   * 不修改目标 APK 签名、不使用 Zygisk 或 ELF PLT/GOT Hook、不强塞跨代 Vulkan 驱动，不触发商业游戏反作弊与老机型 `gralloc` 显存格式崩溃，也不与 `Uperf` 等性能调度模块冲突。
3. **清理 Android 系统遗留的卸载残留规则**
   * Android 卸载应用后不会自动清除 `Settings.Global` 中的 `angle_gl_driver_selection_pkgs`，本模块支持自动识别已卸载应用的残留规则并一键清理。

---

## 核心特性

* **全离线原生 WebUI**：在 KernelSU / KernelSU-Next / APatch 管理器中点击“打开”即可使用，自动适配深色/浅色模式，零外部 CDN 依赖。
* **双全局策略 + Zygote 待重启检测**：
  * **全局默认：原生驱动（推荐）**：不设任何规则即可全局走原生；下方仅需为指定游戏/应用勾选 `单独 ANGLE`。
  * **全局默认：ANGLE**：不设任何规则即可全局走 ANGLE；下方仅需为不兼容应用（如 Edge Gallery、桌面、相机等）勾选 `单独原生`。
  * 自动比对 `zygote64` 当前开机预加载的驱动与所选全局策略，按方向给出精准提示（原生切 ANGLE 时新启动应用可提前生效、建议重启统一整机；ANGLE 切回原生需重启 1 次生效）。
* **直观动态按钮 + 当前桌面置顶**：每个应用的默认按钮实时显示去向（`跟随全局 (原生)` / `跟随全局 (ANGLE)` / `跟随全局 (待重启)`），自动识别当前默认桌面（并排除未设默认时的 `android` 选择器）加上 `当前桌面` 徽章置顶显示，无需在数百个系统应用里翻找。
* **单应用免重启即时生效**：切换 `跟随全局` / `单独 ANGLE` / `单独原生` 时可选自动 `am force-stop` 目标应用，重新打开即刻切换。
* **硬件驱动规格展示**：顶部自动识别 GPU 型号、系统原厂 OpenGL ES / Vulkan 版本（如 `Vulkan 1.1.128`）及系统 Vulkan Loader 上限（按 `boot_id` 缓存，零重复开销）。
* **实时 `/proc/<pid>/maps` + 子进程驱动核验**：每个应用旁均带 **「检测」** 按钮，结合 `zygote64` 预加载状态精准识别双库映射，直观显示中文实时状态（支持识别 ANGLE 转译、原厂 OpenGL ES / Vulkan，以及模拟器/容器子进程内置的 Mesa Turnip `Vulkan 1.3+` 驱动）。
* **配置持久与解耦**：规则独立保存在 `/data/adb/angle_app_switch/`，无论是使用系统内置 ANGLE 库还是升级第三方 ANGLE 库模块，都不会覆盖或重置你的应用规则。

---

## 兼容性要求

| 环境 | 支持情况 |
| :--- | :--- |
| **Android 15 / 16 / 17+** | **开箱即用**（系统 `/system/lib64/` 已内置 `libEGL_angle.so` / `libGLESv2_angle.so`，`libEGL.so` 原生支持单应用加载系统 ANGLE 与单应用回退原生驱动） |
| **Android 10 ~ 14** | 需搭配第三方 ANGLE 库模块或独立 ANGLE APK（并配置 `angle_debug_package`），否则系统无内置 ANGLE 库可加载 |
| **芯片平台** | 架构无关（骁龙 Adreno / 天玑 Mali & Immortalis / Tensor / Exynos 等支持 Vulkan 1.1+ 的设备均可） |
| **Root 管理器** | **KernelSU / KernelSU-Next / APatch**（直接内置 WebUI）；**Magisk** 需搭配 [KsuWebUIStandalone](https://github.com/5ec1cff/KsuWebUIStandalone) 或 MMRL 打开界面 |

---

## 安装与使用

1. 从 Releases 下载最新的 `AngleAppSwitch-v*.zip`（或克隆仓库执行 `./build.sh` 构建）。
2. 在 **KernelSU / APatch** 管理器中刷入模块并**重启一次手机**（首次安装会自动导入系统现有的 `angle_gl_driver_selection_*` 规则）。
3. 重启后在管理器模块页点击 **打开（WebUI）**：
   * 顶部选择全局默认策略（切换全局策略需重启手机 1 次生效，不配单应用规则也可直接全局生效）；
   * 搜索目标应用，点击 **`跟随全局`** / **`单独 ANGLE`** / **`单独原生`**（单应用例外免重启立即生效）；
   * 启动一次目标应用后，点击右侧 **`检测`** 即可验证实际加载的驱动。

### 命令行接口（可选）

模块内置了纯 POSIX `sh` 控制脚本 `/data/adb/modules/AngleAppSwitch/bin/angle_ctl.sh`，可在 Root 终端直接调用：

```sh
# 查看当前全局状态与 ANGLE 库来源
sh /data/adb/modules/AngleAppSwitch/bin/angle_ctl.sh status

# 为指定包名设置驱动模式（angle | native | default）并自动强停生效
sh /data/adb/modules/AngleAppSwitch/bin/angle_ctl.sh set com.google.ai.edge.gallery native 1

# 切换全局默认策略（native | angle，需重启手机 1 次生效）
sh /data/adb/modules/AngleAppSwitch/bin/angle_ctl.sh set_global native

# 检测某应用当前实际 GPU 驱动状态
sh /data/adb/modules/AngleAppSwitch/bin/angle_ctl.sh check_app com.google.ai.edge.gallery

# 清理已卸载应用的系统残留规则
sh /data/adb/modules/AngleAppSwitch/bin/angle_ctl.sh prune
```

---

## 本地构建

```bash
chmod +x build.sh
./build.sh
# 产物位于 dist/AngleAppSwitch-v*.zip
```

仓库已内置 GitHub Actions（[.github/workflows/release.yml](.github/workflows/release.yml)）：推送 `v*` 标签（如 `git tag v1.1.4 && git push origin v1.1.4`）即可自动校验语法、打包模块 `.zip`、生成 KernelSU OTA 所需的 `update.json` 并发布 GitHub Release。

---

## English Summary

**ANGLE Per-App Switch** is a lightweight (< 20 KB), zero-hook, architecture-independent **KernelSU / APatch** module with a built-in offline **WebUI** for switching between **ANGLE (OpenGL ES on Vulkan)** and **vendor native OpenGL ES drivers**—per-app overrides take effect immediately without rebooting, while global policy switches automatically detect Zygote preload state and prompt when a reboot is needed.

* Works standalone with Android 15+ built-in system ANGLE libraries, or alongside any third-party ANGLE library module without losing per-app rules across module updates.
* Fixes crashes in apps relying on vendor OpenCL-GL interop (e.g., **Google AI Edge Gallery** LiteRT GPU inference) when global ANGLE is enabled, and auto-detects & pins your current default Home Launcher for quick toggling.
* Displays GPU hardware & vendor OpenGL ES / Vulkan API versions (`cmd gpu vkjson` bit-decoded & cached per boot), plus Zygote-aware real-time `/proc/<pid>/maps` verification across main and child processes (detecting ANGLE, vendor GLES/Vulkan, and bundled Mesa Turnip `Vulkan 1.3+` drivers) and one-click cleanup of leftover rules from uninstalled packages.

## License

[MIT License](LICENSE)

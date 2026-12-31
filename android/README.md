# MathNote Android

独立的原生 Android 客户端，使用 Kotlin、Jetpack Compose Material 3 和 C++ 笔迹内核。

## 已实现

- Material 3 明暗主题；Android 12 及以上支持系统动态配色
- 820 × 1160 文档坐标系，显示缩放不改变笔迹几何
- 压感笔、圆珠笔、钢笔、平口矩形荧光笔
- 手写笔压感；手指和鼠标使用固定 0.5 压力
- 消费 `MotionEvent` 历史采样点，单活动指针书写
- 手写笔防误触（手掌拒绝）：
  - 手写笔（`TOOL_TYPE_STYLUS` / `TOOL_TYPE_ERASER`）书写或擦除期间忽略手指 `TOOL_TYPE_FINGER`
  - 手写笔抬笔后 500 ms 内继续忽略手指，避免手掌落回屏幕产生误笔
  - 手掌先落在屏幕上时不会锁死活动指针：手写笔一旦落下，自动丢弃尚未完成的手指笔迹并交给手写笔
  - “仅手写笔” FilterChip 开关：忽略所有手指绘制（手写笔、橡皮和鼠标仍可用），通过 `SharedPreferences` 持久化
- 橡皮擦除：
  - 手写笔橡皮头（`TOOL_TYPE_ERASER`）
  - 手写笔主/副按键（`BUTTON_STYLUS_PRIMARY` / `BUTTON_STYLUS_SECONDARY`）按住时临时作为橡皮，擦除后保持当前笔刷/工具选择不变
  - 工具栏“橡皮”按钮：显式橡皮工具，点选任一画笔即退出；方便手指或没有侧键的手写笔使用
  - 点级局部擦除（默认半径 20，范围 5–45，2 单位步长重采样），被擦断的笔迹自动拆分为多段；一次擦除手势对应一步撤销
  - 擦除时显示圆形橡皮光标，再点选中的橡皮可调节半径。
- 颜色、粗细和当前页清空
- 每个笔记本独立保存最多 50 步撤销/重做历史，覆盖笔划、擦除、页面和清空操作
- 新建、删除和前后切换页面，始终为笔记本保留至少一页
- 启动进入笔记库，支持搜索、新建、切换笔记本，点编辑器标题可重命名。
- 平板横屏宽窗口（至少 760 dp）默认适宽，拖动右侧滚动条移动纸张；点左上角页面图标显示缩略图。顶部选笔，再点调粗细。右上角「更多」切换仅手写笔、方格、整页或专注书写。Android 12 起控件跟随系统动态色。
- 使用应用私有目录中的 `notebooks.json` 自动保存笔记本、页面和完整笔迹，重启后恢复
- 修复：落笔、擦除、撤销/重做、清空、翻页后顶栏按钮与页面控件不刷新的问题（`NotebookController` 不是 Compose 状态对象，现在在 `MathNoteApp` 中读取 `revision` 派生界面数据，保证整屏正确重组）
- C++ 几何结果与桌面 TypeScript 渲染逐命令数值对照

当前版本专注手写与本地笔记，尚未接入 PDF、AI 和云同步。撤销/重做历史仅保留在本次进程内。

## 结构

```text
app/                    Android 应用与 Material 3 UI
  src/main/cpp/         CMake 与 JNI 桥接
  src/main/java/        Compose UI、笔记控制器、JSON 存储与原生 MotionEvent 输入
    cn/mathnote/ink/
      InkSurfaceView.kt 原生触摸视图：笔迹、压感、手掌拒绝、临时/显式橡皮
      StylusGesture.kt  纯 Kotlin 手写笔工具分类与手掌拒绝时间窗策略
      InkEraser.kt      纯 Kotlin 页面坐标点级橡皮算法
  src/test/java/        JVM 单元测试（StylusGestureTest、InkEraserTest）
core/                   可移植 C++17 笔迹内核
  tests/                C++ 单元测试和 TypeScript 对照测试
```

笔刷参数、压力曲线、Catmull–Rom 重采样、轮廓、圆头和平头端点全部位于 `core/ink_core.cpp`。Android 只负责把内核输出的命令绘制到 `android.graphics.Canvas`，避免各平台分别调整算法导致笔迹不一致。手写笔策略与橡皮算法是 Android 侧新增的纯 Kotlin 逻辑，不改动 `core/`，因此不影响其他平台与跨平台几何对照测试。

## 构建

需要 JDK 17、Android SDK 35、Android NDK 27.0.12077973 和 CMake 3.22.1。系统默认的 OpenJDK 27 过新，Gradle 8.9 / AGP 8.7.3 应使用 JDK 17。可以直接用 Android Studio（指定 JDK 17）打开本目录，或按下述命令行构建。

本机已验证的工具链全部放在 `/Volumes/data/toolchains`（不占用系统盘缓存）：

| 组件 | 路径 | 版本 |
| --- | --- | --- |
| JDK 17 (Temurin) | `/Volumes/data/toolchains/jdk17/Contents/Home` | 17.0.21.1 |
| Android SDK | `/Volumes/data/toolchains/android-sdk` | cmdline-tools 12.0，platform 35，build-tools 35.0.0 |
| NDK / CMake | `$ANDROID_HOME/ndk/27.0.12077973`、`$ANDROID_HOME/cmake/3.22.1` | 27.0.12077973 / 3.22.1 |
| Gradle 缓存 | `/Volumes/data/toolchains/gradle-home` | Gradle 8.9（wrapper 下载） |
| 模拟器 / 系统镜像 | `$ANDROID_HOME/emulator`、`system-images;android-35;google_apis;arm64-v8a` | emulator 37.3.10 |

### 环境变量与构建命令

每次构建前设置：

```bash
export JAVA_HOME=/Volumes/data/toolchains/jdk17/Contents/Home
export ANDROID_HOME=/Volumes/data/toolchains/android-sdk
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export GRADLE_USER_HOME=/Volumes/data/toolchains/gradle-home
export ANDROID_USER_HOME=/Volumes/data/toolchains/android-user
export ANDROID_AVD_HOME=/Volumes/data/toolchains/android-avd
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"

cd /Volumes/data/mathnote/android
./gradlew clean assembleDebug --no-daemon
./gradlew testDebugUnitTest --no-daemon
```

- APK 输出：`app/build/outputs/apk/debug/app-debug.apk`（约 10.4 MiB，`applicationId cn.mathnote`，`minSdk 26`，`targetSdk 35`）。
- 已验证：`./gradlew clean assembleDebug testDebugUnitTest --no-daemon` 成功；单元测试 19 个全部通过（`InkEraserTest` 10 个 + `StylusGestureTest` 9 个）。
- 注意：`MainActivity.kt` 不再 `import androidx.compose.foundation.layout.weight`（该符号在新版 Compose 中为 internal，会导致 `compileDebugKotlin` 失败）；`RowScope/ColumnScope` 内的 `.weight(1f)` 可直接使用。

### 从零安装 SDK（可选）

```bash
# 1. JDK 17（Adoptium Temurin aarch64 tar.gz 解压到 /Volumes/data/toolchains/jdk17）
# 2. commandline-tools 解压到 $ANDROID_HOME/cmdline-tools/latest
SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
yes | "$SDKMANAGER" --sdk_root="$ANDROID_HOME" --licenses
yes | "$SDKMANAGER" --sdk_root="$ANDROID_HOME" \
  "platform-tools" "platforms;android-35" "build-tools;35.0.0" \
  "ndk;27.0.12077973" "cmake;3.22.1"
# 模拟器（可选）
yes | "$SDKMANAGER" --sdk_root="$ANDROID_HOME" \
  "emulator" "system-images;android-35;google_apis;arm64-v8a"
```

## 模拟器运行与验证

本机（macOS arm64，Hypervisor.framework 可用，`emulator -accel-check` 返回 `accel: 0`）已成功以无窗口模式启动 API 35 arm64 模拟器并验证应用。

```bash
# 创建 AVD（avdmanager 直接读取 ANDROID_HOME / ANDROID_AVD_HOME，不接受 --sdk_root 参数）
echo no | "$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" create avd \
  -n mathnote_api35 -k "system-images;android-35;google_apis;arm64-v8a" -d pixel_6 --force
# 已把 $ANDROID_AVD_HOME/mathnote_api35.avd/config.ini 调整为：
#   hw.ramSize=3072M, disk.dataPartition.size=4G, hw.keyboard=yes, hw.gpu.enabled=yes

# 启动（冷启动约 16 秒；日志可重定向到文件）
TMPDIR=/Volumes/data/toolchains/tmp "$ANDROID_HOME/emulator/emulator" \
  -avd mathnote_api35 -no-window -no-audio -no-boot-anim \
  -gpu swiftshader_indirect -accel on -no-snapshot -netdelay none -netspeed full

# 安装、启动、截图
adb -s emulator-5554 install -r app/build/outputs/apk/debug/app-debug.apk
adb -s emulator-5554 shell am start -W -n cn.mathnote/.MainActivity
adb -s emulator-5554 exec-out screencap -p > /Volumes/data/toolchains/android/mathnote-android.png
adb -s emulator-5554 shell uiautomator dump /sdcard/ui.xml
```

已验证的模拟器交互（截图位于 `/Volumes/data/toolchains/android/`，`verify-*.png`）：

- 启动界面与 UI 层级（`mathnote-android.png`）
- 手指与模拟手写笔（`adb shell input stylus swipe ...`，框架上报 `TOOL_TYPE_STYLUS` 并带合成压力）书写；压感笔压力值在 0.05–1 之间变化
- 橡皮 FilterChip 局部擦除横线并自动拆分笔迹（`verify-02-eraser.png`）
- 撤销 / 重做 / 清空 / 撤销清空（顶栏按钮启用状态与页面内容同步刷新）
- “仅手写笔”开关：手指滑动被忽略、手写笔滑动可写；强制停止并重启后开关状态保持（`verify-08-stylus-only.png`、`verify-09-stylus-only-persisted.png`）
- 手掌拒绝时间窗：关闭“仅手写笔”后，手写笔抬笔后立即执行的手指滑动被忽略，等待 1.2 秒后的手指滑动正常落笔（`verify-10-palm-reject.png`）
- 新建/切换/删除/撤销删除页面，新建/切换笔记本，强制停止重启后 `notebooks.json` 完整恢复（`verify-16-back-to-first.png`、`verify-17-persisted-restart.png`）

### 模拟器限制（未做真实硬件验证的部分）

- 模拟器没有真实手写笔硬件：`adb shell input stylus` 只能提供 `TOOL_TYPE_STYLUS` 与合成压力（压力值在 0.05/1 之间跳变），无法检验真实笔的压感曲线、倾斜、悬停（hover）与掌压。
- `adb shell input` 无法在手写过程中注入第二个触点，因此“手掌先落笔 → 手写笔接管并丢弃未完成手指笔迹”这一多指场景由 `StylusPalmGate` 单元测试与代码路径保证，未在模拟器上做端到端验证。
- `adb shell input` 无法注入 `TOOL_TYPE_ERASER` 或 `BUTTON_STYLUS_PRIMARY/SECONDARY` 按键状态，因此“橡皮头 / 侧键临时橡皮、保持当前笔刷不变”由 `StylusToolTypes` 单元测试与代码路径保证，未在模拟器上做端到端验证；显式“橡皮”FilterChip 复用同一套擦除逻辑并已在模拟器上验证。
- Android 工具仍会在 `~/.android` 写入约 24 KB 的 `adbkey` 等小配置文件；SDK、系统镜像、AVD（约 1.7 GB）、Gradle 缓存（约 1.1 GB）和 JDK 全部位于 `/Volumes/data/toolchains`。

## 验证笔迹一致性

在 MathNote 项目根目录执行（不涉及本次 Android 侧改动）：

```bash
bash android/core/test.sh
# 或
npm run test:android-core
```

测试先编译并运行 C++ 单元测试，再让 C++ 与桌面 TypeScript 对同一组输入生成几何命令，逐项比较命令类型和坐标数值。后续 iOS、HarmonyOS 应复用同一个 `core/`，不要复制后再分别修改。

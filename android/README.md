# MathNote Android

平板优先的原生 Android 客户端。使用 Kotlin、Jetpack Compose Material 3、Android `PdfRenderer` 和共享的 C++17 笔迹内核。通用操作见[阅读、圈题和旁聊](../README.md#从阅读到追问)。

## 阅读与 AI

1. 笔记库 →「导入 PDF」，通过系统文件选择器选取 1–2000 页、最多 200 MB 的文件。应用把副本存入 `filesDir/<笔记 ID>.pdf`。每页分别记录原始 PDF 页索引、纸张尺寸和矢量笔迹，可混排空白页。删除一页后可以撤销，删除整本笔记才清理副本。
2. 平板（`smallestScreenWidthDp >= 600`）默认单指纵向滚动、手写笔书写；手机首次使用可用手指写。左上角展开缩略图，双指可以边缩放边移动。停在任意页缝时两页均可操作。只有在末页继续上拉到提示出现后放手，才会自动添加空白页。
3. 点「圈选提问」，用笔或单指圈取题目，沿对角线直拖可框选。完成后自动回到先前的输入模式。右栏可以预览、移除选区、输入问题、停止或重试。点回答上的页码回到题目。
4. 主对话下点「在旁聊追问」引用这一次问答。拖动顶栏短滑杆可查看任意一栏；拖动分隔条能将左侧笔记扩展至整个窗口。纸面放大倍率单独在「纸张与缩放」调整，最高 800%。宽度至少 920 dp 时「更多」中可选三栏同屏，也可在「更多 → 跳转到页码」输入页码直达该页。滑杆按住时实时跟手，松手靠近各栏边缘（笔记齐左、双栏右缘齐右、旁聊齐右、主对话左缘齐左）自动吸附贴边，旋转后仍贴齐，停在中间则保留原位置。各栏带 16 dp 圆角与 1 dp 描边，栏间距和外留白都是 12 dp（均在系统安全区内）。应用使用 Material 自适应图标并支持 Android 13 单色主题图标。

在 AI 设置中填写支持图片的 HTTPS Chat Completions 服务。API Key 通过 Android Keystore 的不可导出密钥加密保存，和接口地址绑定。发送范围与历史规则见[AI 设置与隐私](../README.md#ai-设置与隐私)。对话、草稿和图片不写入笔记库。

## 已实现

- Material 3 明暗主题；Android 12 及以上支持系统动态配色
- 空白页使用 820 × 1160 文档坐标系，显示缩放不改变笔迹几何
- 压感笔、圆珠笔、钢笔、平口矩形荧光笔
- 手写笔压感；手指和鼠标使用固定 0.5 压力
- 消费 `MotionEvent` 历史采样点，单活动指针书写
- 手写笔防误触（手掌拒绝）：
  - 手写笔（`TOOL_TYPE_STYLUS` / `TOOL_TYPE_ERASER`）书写或擦除期间忽略手指 `TOOL_TYPE_FINGER`
  - 手写笔抬笔后 500 ms 内继续忽略手指，避免手掌落回屏幕产生误笔
  - 手掌先落在屏幕上时不会锁死活动指针：手写笔一旦落下，自动丢弃尚未完成的手指笔迹并交给手写笔
  - 「仅手写笔」状态通过 `SharedPreferences` 保存。开启时单指可滚动，主动圈选时可用手指选择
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
- 顶部选笔，再点当前笔调色、调粗细。纸张提供白纸、白色方格和淡黄方格。Adwaita Sans 随包分发，沿用 Material 字号层级、系统文字缩放和中文字体回退。
- 使用应用私有目录中的 `notebooks.json` 自动保存笔记本、页面和完整笔迹，重启后恢复
- C++ 几何结果与桌面 TypeScript 渲染逐命令数值对照

旋转设备时保留撤销历史和对话。结束进程后从本地笔记恢复，撤销历史仅在内存中保留。

## 结构

```text
app/                    Android 应用与 Material 3 UI
  src/main/cpp/         CMake 与 JNI 桥接
  src/main/java/        Compose UI、笔记控制器、JSON 存储与原生 MotionEvent 输入
    cn/mathnote/ink/
      InkSurfaceView.kt 原生触摸视图：笔迹、压感、手掌拒绝、临时/显式橡皮
      StylusGesture.kt  纯 Kotlin 手写笔工具分类与手掌拒绝时间窗策略
      InkEraser.kt      纯 Kotlin 页面坐标点级橡皮算法
      PaperViewport.kt  连续页面、坐标映射、双指锚点、末页阻尼
      VisiblePdfPage.kt 可见页预览及高倍率局部渲染任务
      QuestionSelection.kt 选区遮罩与原题位置
    cn/mathnote/data/   笔记持久化、PDF 导入与有界位图缓存
    cn/mathnote/study/  全景布局、主对话、旁聊、凭据和网络请求
  src/test/java/        JVM 单元测试
core/                   可移植 C++17 笔迹内核
  tests/                C++ 单元测试和 TypeScript 对照测试
```

笔刷参数、压力曲线、Catmull–Rom 重采样、轮廓、圆头和平头端点全部位于 `core/ink_core.cpp`。Android 只负责把内核输出的命令绘制到 `android.graphics.Canvas`，避免各平台分别调整算法导致笔迹不一致。手写笔策略与橡皮算法是 Android 侧新增的纯 Kotlin 逻辑，不改动 `core/`，因此不影响其他平台与跨平台几何对照测试。

## 构建

需要 JDK 17、Android SDK 35、Android NDK 27.0.12077973 和 CMake 3.22.1。系统默认的 OpenJDK 27 过新，Gradle 8.9 / AGP 8.7.3 应使用 JDK 17。可以直接用 Android Studio（指定 JDK 17）打开本目录，或按下述命令行构建。

以下是外置盘配置示例，可按本机安装位置替换：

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

# 从仓库根目录进入 Android 工程
cd android
./gradlew assembleDebug testDebugUnitTest --no-daemon
```

- APK 输出：`app/build/outputs/apk/debug/app-debug.apk`（`applicationId cn.mathnote`，`minSdk 26`，`targetSdk 35`）。
- 49 项 JVM 测试覆盖笔输入、局部擦除、PDF 区域、连续页面、工作区布局与 AI 服务配置。

### 从零安装 SDK（可选）

```bash
# 1. JDK 17（Adoptium Temurin aarch64 tar.gz 解压到 /Volumes/data/toolchains/jdk17）
# 2. commandline-tools 解压到 $ANDROID_HOME/cmdline-tools/latest
SDKMANAGER="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
"$SDKMANAGER" --sdk_root="$ANDROID_HOME" --licenses
"$SDKMANAGER" --sdk_root="$ANDROID_HOME" \
  "platform-tools" "platforms;android-35" "build-tools;35.0.0" \
  "ndk;27.0.12077973" "cmake;3.22.1"
# 模拟器（可选）
"$SDKMANAGER" --sdk_root="$ANDROID_HOME" \
  "emulator" "system-images;android-35;google_apis;arm64-v8a"
```

## 模拟器运行与验证

可在 Android Studio 创建 API 35 平板模拟器。以下为 Apple Silicon 命令行示例，请在单独的测试 AVD 上操作：

```bash
# 创建 AVD（avdmanager 直接读取 ANDROID_HOME / ANDROID_AVD_HOME，不接受 --sdk_root 参数）
echo no | "$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" create avd \
  -n mathnote_tablet35 -k "system-images;android-35;google_apis;arm64-v8a" -d pixel_tablet

# 启动后在另一个终端执行安装命令
"$ANDROID_HOME/emulator/emulator" -avd mathnote_tablet35 -no-snapshot

# 确认 adb devices 中的模拟器序列号
adb -s emulator-5554 install -r app/build/outputs/apk/debug/app-debug.apk
adb -s emulator-5554 shell am start -W -n cn.mathnote/.MainActivity
```

已在 API 35 arm64 模拟器验证：

- 全新安装时的单指滚动、双指缩放、横竖屏、395 dp 窄窗口、深色、笔刷菜单和 101 笔测试笔记。
- 500 页混合比例 PDF 的跨页滚动、相邻页落笔、模拟手写笔取消、跨页撤销重做、末页上拉新增及撤销。
- 在「仅手写笔」下用手指选题、接收模拟服务回答、返回原页与旁聊引用；分隔条拖动、顶栏滑杆、三栏同屏及 800% 局部渲染。

### 模拟器限制（未做真实硬件验证的部分）

- 模拟器没有真实手写笔硬件：`adb shell input stylus` 只能提供 `TOOL_TYPE_STYLUS` 与合成压力（压力值在 0.05/1 之间跳变），无法检验真实笔的压感曲线、倾斜、悬停（hover）与掌压。
- `adb shell input` 无法在手写过程中注入第二个触点，因此“手掌先落笔 → 手写笔接管并丢弃未完成手指笔迹”这一多指场景由 `StylusPalmGate` 单元测试与代码路径保证，未在模拟器上做端到端验证。
- `StylusToolTypes` 测试覆盖临时橡皮策略。不同品牌的橡皮端、悬停侧键、独立按键和手掌事件仍需真机验证。模拟回答仅用于检查请求与界面行为。

## 验证笔迹一致性

在 MathNote 项目根目录执行：

```bash
bash android/core/test.sh
# 或
npm run test:android-core
```

测试先运行 C++ 单元测试，再让 C++ 与桌面 TypeScript 对同一组输入生成几何命令，逐项比较命令类型和坐标数值。iOS、HarmonyOS 工程也直接编译这份 `core/`。

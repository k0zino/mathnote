# MathNote for HarmonyOS NEXT（鸿蒙手写数学笔记）

MathNote 的 HarmonyOS NEXT（Stage 模型，ArkTS + ArkUI）客户端。面向手机与平板，手写优先，支持压感手写笔、按键/悬浮球之外的完整笔记流程：笔记库、页面管理、笔刷、橡皮、撤销/重做、自动保存。

笔迹几何与压感变宽算法**直接复用仓库共享的 C++ ink core**（`android/core/ink_core.cpp` + `ink_core.hpp`），通过 NAPI（`libink.so`）调用，**没有复制或 fork** 核心代码。

---

## 1. 功能

- **笔记库**：按名称搜索、新建、打开、改名、删除笔记（删除有确认弹窗），显示页数与最近更新时间；数据文件位于应用沙箱 `filesDir/mathnote_library.json`。
- **平板横屏**：窗口宽度至少 800 vp 时支持适宽书写，用右侧滑块浏览整页。左上角按需展开缩略图。顶部选笔、调色，再点当前笔调整粗细；「更多」可切换仅手写笔、方格和专注书写。
- **编辑器**：820 × 1160 文档坐标，与桌面端 / Android 端一致；页面切换（上一页/下一页）、添加页、删除页（至少保留 1 页）。
- **工具**：压感笔（Pen）、圆珠笔（Ballpoint）、钢笔（Fountain）、荧光笔（Highlighter，alpha 0.45、平口矩形笔尖）、橡皮（按笔画命中整笔擦除，一次拖动 = 一步撤销）。
- **颜色与粗细**：6 色色板 + 粗细滑块（0.5–3.0，橡皮映射为半径 10–31 文档单位）；每种工具独立记忆颜色与粗细（preferences）。
- **撤销 / 重做**：每本笔记独立历史栈（最多 50 步），支持笔迹、擦除、清空、加页/删页；**清空本页**带确认弹窗。
- **自动保存**：每次落笔、擦除、翻页、增删页后同步写入 JSON 文件；标题栏显示「已自动保存 HH:mm:ss」或「保存失败」。
- **手写笔支持**：真实压力（`touchEvent.pressure` + 合并历史点 `HistoricalPoint.force`）、合并采样点（`getHistoricalPoints()`，不丢帧内中间点）、压感归一化、手指固定压感 0.5、手写笔优先抢占手指笔迹（防误触）、「仅手写笔」开关（持久化）、手写笔记（Cancel 事件）处理。

## 2. 目录结构

```
harmony/
├── AppScope/
│   ├── app.json5                         # bundleName: cn.mathnote.harmony
│   └── resources/base/{element,media}/   # 应用名、应用图标
├── build-profile.json5                   # compatibleSdkVersion 5.0.0(12), compileSdkVersion 5.0.1(13)
├── hvigorfile.ts / oh-package.json5 / hvigor/hvigor-config.json5
├── entry/
│   ├── build-profile.json5               # externalNativeOptions -> src/main/cpp/CMakeLists.txt
│   ├── hvigorfile.ts / oh-package.json5  # 依赖 libink.so (file:./src/main/cpp/types/libink)
│   ├── obfuscation-rules.txt
│   └── src/main/
│       ├── module.json5                  # EntryAbility, phone + tablet
│       ├── cpp/
│       │   ├── CMakeLists.txt            # 编译 ink_napi.cpp + ../../../../../android/core/ink_core.cpp
│       │   ├── ink_napi.cpp              # NAPI: renderStroke(points, brush, size) -> number[]
│       │   └── types/libink/{index.d.ts, oh-package.json5}
│       ├── ets/
│       │   ├── entryability/EntryAbility.ets
│       │   ├── pages/Index.ets           # 根页面：@Provide NotebookController，切换笔记库/编辑器
│       │   ├── components/
│       │   │   ├── LibraryView.ets       # 笔记库
│       │   │   ├── EditorView.ets        # 编辑器（顶栏、画布、工具栏、页码栏）
│       │   │   └── InkCanvas.ets         # 双 Canvas + TouchEvent 手写/擦除状态机
│       │   ├── ink/
│       │   │   ├── InkNative.ets         # libink.so 类型化封装
│       │   │   ├── InkRenderer.ets       # 渲染核心命令流（MoveTo/LineTo/Close/Circle/Rect）
│       │   │   ├── InkGeometry.ets       # 视口 vp <-> 页面坐标、橡皮命中测试
│       │   │   └── Stylus.ets            # 手写笔 API 隔离层：工具分类、压力归一化、时间戳
│       │   └── model/
│       │       ├── Types.ets             # 数据结构、工具/笔刷枚举、色板
│       │       ├── NotebookStore.ets     # 文件 JSON + preferences 读写、反序列化校验
│       │       ├── NotebookController.ets# 笔记/页/笔迹状态机、撤销重做、自动保存
│       │       └── Format.ets            # 时间格式化
│       └── resources/base/{element,media,profile}/
└── tools/host_test/                      # 主机侧 NAPI 包装测试（假 NAPI 层 + 真实 C++ core）
```

## 3. 架构

```
ArkUI (ArkTS, 状态管理 V1)
  Index (@Provide NotebookController)
   ├─ LibraryView ── 新建/打开/删除 ──► NotebookController
   └─ EditorView ── 状态同步 (syncAll) ──► NotebookController ──► NotebookStore
        │                                      │                     ├─ filesDir/mathnote_library.json
        │ props: strokes / renderVersion       │                     └─ preferences: mathnote_prefs
        ▼                                      └─ 撤销/重做历史（每本笔记独立，内存）
     InkCanvas
        ├─ onTouch(TouchEvent) ──► Stylus.ets（sourceTool / pressure / HistoricalPoint / Cancel）
        ├─ live Canvas ──► InkNative.renderStroke(livePoints, brush, size) ──► libink.so
        └─ committed Canvas ──► 每个 stroke 的命令缓存 ──► libink.so（仅首次/翻页后计算）
                                      │
                                      ▼
                       NAPI (ink_napi.cpp) ──► mathnote::ink::buildStrokeCommands
                                                 (android/core/ink_core.cpp，共享)
```

### 3.1 数据格式

- 笔迹 `InkStroke`：`{ id, brush(0..3), size, color, points }`，`points` 为扁平数组 `[x, y, pressure(0..1), tMs, ...]`。
- 命令流（NAPI 返回）：`[type, v0, v1, v2, v3, ...]`，每条命令 5 个数；`1=MoveTo(x,y)`、`2=LineTo(x,y)`、`3=Close()`、`4=Circle(cx,cy,r)`、`5=Rect(x,y,w,h)`，与 `jni_bridge.cpp` 的输出布局一致。
- 库文件 `mathnote_library.json`：`{ version, currentNotebookId, notebooks: [{ id, name, updatedAt, currentPageId, pages: [{ id, strokes }] }] }`。读取时做完整校验与字段回退（损坏的笔迹/页会被跳过），并忽略不足 4 个数的尾部点。
- 偏好 `mathnote_prefs`：`stylusOnly`、`currentTool`、`tool_color_<tool>`、`tool_size_<tool>`。

### 3.2 双 Canvas 渲染

`InkCanvas` 由两个全尺寸 `Canvas` 叠放组成：

- **下层 committed Canvas**：白纸 + 已提交笔迹。每条笔迹的 C++ 命令流按 `stroke.id` 缓存（提交的笔迹不可变），仅在首次绘制、翻页后或擦除实时预览时重绘；之后整页重绘都复用缓存，不再调用 NAPI。
- **上层 live Canvas**：当前书写中的笔迹，每个输入帧清空并用 NAPI 重新计算整条 live 笔迹（含帧内合并历史点）；橡皮时为红色半径指示圈。
- 抬笔时先把完成的笔画交给 `NotebookController.addStroke`（自动保存并 `renderVersion+1`），`InkCanvas` 在下一个宏任务（`setTimeout(0)`）用已更新的 `@Prop strokes` 重绘 committed Canvas，然后清空 live Canvas——两层在同一帧切换，不会闪烁。live 画布在重绘完成前一直保留整笔，因此不会出现「抬笔闪空」。

### 3.3 NAPI 包装（`entry/src/main/cpp/ink_napi.cpp`）

- 导出 `renderStroke(points: number[], brush: number, size: number): number[]`，模块名 `ink` → `libink.so`。
- `points` 必须为数字数组，按 4 个一组解析，尾部不足 4 个的值忽略；`brush` 越界回退到 `Pen(0)`；`size <= 0` 或 `NaN` 回退到 `1.0`，上限 16；类型错误抛出 `TypeError`，不会崩溃。
- `CMakeLists.txt` 直接编译 `../../../../../android/core/ink_core.cpp` 并 include 其目录，C++17，链接 `libace_napi.z.so`。

## 4. 手写笔 API 调研与实现（`ets/ink/Stylus.ets`）

所有与版本相关的输入处理都隔离在 `Stylus.ets` 与 `InkCanvas.ets` 的 `handleXxx()` 中。依据的官方文档（2026-12 抓取镜像，原始链接）：

- 触摸事件（TouchEvent / TouchObject / HistoricalPoint / getHistoricalPoints）：
  <https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-universal-events-touch>
- BaseEvent（sourceTool / pressure / tiltX / tiltY / rollAngle）：
  <https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-universal-events-click>
- SourceTool / SourceType 枚举：
  <https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-gesture-settings>
- 触屏输入指南（手写笔 tilt/roll、重采样、getHistoricalPoints）：
  <https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-interaction-development-guide-touch-screen>
- TouchType 枚举（Cancel 语义）：
  <https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-appendix-enums>

| 能力 | 文档化 API | 起始版本 | 本项目用法 |
|---|---|---|---|
| 区分手指/手写笔 | `BaseEvent.sourceTool: SourceTool`（`Finger=1`、`Pen=2`；`MOUSE=7`、`TOUCHPAD=9` 自 API 12） | API 9（MOUSE/TOUCHPAD 为 API 12） | `StylusTool.classify(event.sourceTool)` |
| 事件级压力 | `BaseEvent.pressure: number`，典型 `[0,1]`（部分设备可能 >1） | API 9 | `pressureForCurrentTouch(event)`，归一化并 clamp 到 `[0.05, 1]` |
| 合并历史点 | `TouchEvent.getHistoricalPoints(): HistoricalPoint[]` | API 10 | Move 时先消费历史点，再消费 `changedTouches` 中的当前点 |
| 历史点压力/时间 | `HistoricalPoint.force`（原始 `[0,65535)`）、`HistoricalPoint.timestamp`（ns）、`HistoricalPoint.touchObject` | API 10 | `pressureForHistoricalPoint(point)` → `clamp(force/65535)`；`force<=0` 时沿用上一采样点压力，避免宽度跳变 |
| 逐触点压力 | `TouchObject.pressure`（原始 `[0,65535)`） | **API 15** | **未使用**：本项目兼容 API 12，且 API 13 SDK 的类型声明里还没有该属性（实测编译报错）。已在 `Stylus.ets` 注释说明，升级到 API 15+ 后可在此文件内替换 |
| 时间戳 | `BaseEvent.timestamp`（ns）、`HistoricalPoint.timestamp`（ns） | API 9 / 10 | `nanosToMillis()` 存入点数据 |
| 手写笔倾角/滚转角 | `BaseEvent.tiltX/tiltY`（API 9）、`rollAngle`（API 17） | 9 / 17 | 未使用（预留扩展，如倾斜笔锋） |
| 橡皮端/侧键 | ArkUI `SourceTool` 枚举**没有**橡皮值；原生 `native_interface_xcomponent.h` 有 `OH_NATIVEXCOMPONENT_SOURCETOOL_RUBBER = 3` | - | `StylusTool.classify` 防御性把数值 `3` 映射为 `StylusEraser`（若未来设备通过 ArkUI 上报）；当前以工具栏「橡皮」工具为准 |
| 手写笔轻捏/双击 | `@kit.Penkit` 的 `stylusInteraction.on('squeeze' / 'doubleTap')` | **API 19（5.1.1）** | 未使用（高于本项目 API 12 基线），见下文扩展建议 |
| 手写笔跟手加速 | `StylusFrameBoost.forceRefreshOneFrame`（`@kit.Penkit`，需 `ohos.permission.STYLUS_FRAME_BOOST`） | **API 26** | 未使用 |

关键行为：

- **压力**：手写笔 `Pen` 使用归一化压力；手指、鼠标/触控板固定 `0.5`（`FINGER_PRESSURE`）；压力非正或非有限值时回退 `0.5`。
- **不丢点**：Move 事件先按 `touchObject.id === activePointerId` 过滤并消费 `getHistoricalPoints()`（文档说明 `changedTouches` 是按屏幕刷新率重采样的点，`touches` 是器件刷新率上报的点），再消费 `changedTouches` 中属于活动指针的当前点；重复坐标点去重。
- **多指与防误触**：同一时刻只有一个活动指针。手写笔落笔时若手指正在书写，立即丢弃手指的未完成笔迹并转交给手写笔（系统随后发给手指的 `Cancel` 会被忽略）；手写笔书写期间所有手指/手掌触摸被忽略。依据文档，手指触摸过程中存在手写笔操作时系统会向手指发送 `TouchType.Cancel`，`handleCancel` 会丢弃未完成笔画。
- **仅手写笔**：开启后 `StylusTool.acceptsDrawing` 拒绝 `Finger` 与 `Mouse/Touchpad`，只有 `Pen`（及数值 3 的防御性橡皮）能落墨；开关状态持久化。
- **橡皮**：整笔命中（活动指针到笔画折线的最短距离 ≤ 橡皮半径 + 2 文档单位），拖动期间在下层 Canvas 实时隐藏命中的笔迹，抬笔后一次性从页面移除（可一步撤销）；按 `Cancel` 则全部恢复。
- **UI 约束**：`InkCanvas` 未使用名为 `size` 的成员（ArkUI 自定义组件基类已有 `size()` 属性方法，会编译冲突），使用 `strokeSize`。

## 5. 打开、构建与运行

### 5.1 DevEco Studio（推荐用于真机/模拟器）

1. 安装 DevEco Studio 5.0.1 及以上（支持 HarmonyOS NEXT API 12+；本项目用 API 13 SDK 编译，`compatibleSdkVersion` 为 `5.0.0(12)`）。
2. 打开 `harmony/` 目录（不是仓库根目录），等待 hvigor 同步完成。若本机 SDK 版本不是 5.0.1(13)，把 `harmony/build-profile.json5` 的 `compileSdkVersion` 调整为已安装的 API 12+ 版本（例如 `5.0.0(12)`），`compatibleSdkVersion` 保持 `5.0.0(12)` 即可。
3. 打开 **File > Project Structure > Signing Configs**，登录华为开发者账号后勾选 **Automatically generate signature**（真机/模拟器运行必须签名；命令行工具不包含华为签名证书）。
4. 选择 `entry` 模块与带手写笔的设备/模拟器（`deviceTypes` 已声明 `phone`、`tablet`），点击 Run。
5. 手写笔验证建议：
   - 进入任意笔记，在平板上用 M-Pencil 书写，顶部「输入：手写笔 · 压感」提示表明事件来自 `SourceTool.Pen`；轻/重压线条粗细应变化（压感笔/钢笔最明显）。
   - 开启「仅手写笔」后用手指或手掌触碰画布不应落墨。
   - 用「橡皮」拖动划过笔迹，抬笔后消失，点「撤销」恢复。
   - 切到系统设置把应用切后台再回来、或杀掉重开，确认笔记内容仍在。

### 5.2 命令行（本机已验证的路径）

本机工具链放在 `/Volumes/data/toolchains/harmony/command-line-tools/`（未安装 DevEco Studio GUI，也未写入系统目录）：

```bash
export DEVECO=/Volumes/data/toolchains/harmony/command-line-tools
export PATH="$DEVECO/tool/node/bin:$PATH"
export HVIGOR_USER_HOME=/Volumes/data/toolchains/harmony/hvigor-home
export NPM_CONFIG_CACHE=/Volumes/data/toolchains/harmony/npm-cache
export OHPM_HOME=/Volumes/data/toolchains/harmony/ohpm-home

cd harmony
"$DEVECO/bin/ohpm" install --all
"$DEVECO/bin/hvigorw" assembleHap --mode module -p product=default -p module=entry@default \
  -p buildMode=debug --no-daemon
```

产物：`harmony/entry/build/default/outputs/default/entry-default-unsigned.hap`。

- 命令行构建**不会签名**，输出为 `-unsigned.hap`，不能直接 `hdc install` 到 HarmonyOS 真机；需要先在 `build-profile.json5` 的 `signingConfigs` 中配置华为签名（或直接用 DevEco 自动签名）。
- 安装到设备（签名后）：`hdc install entry-default-signed.hap`（`hdc` 位于 `sdk/default/openharmony/toolchains/hdc`，本机版本 `3.1.0b`）。
- 主机侧 NAPI 包装测试：`bash harmony/tools/host_test/run_host_test.sh`。

## 6. 本次实际验证了什么

### 6.1 工具链调研结论（macOS arm64，2026-12-28）

| 来源 | 内容 | 是否可匿名下载 | 结果 |
|---|---|---|---|
| `https://huggingface.co/csukuangfj/harmonyos-commandline-tools`（第三方镜像） | `commandline-tools-mac-arm64-5.0.5.200.zip`（2,422,983,374 字节，SHA-256 `5d33c240531ecc417b231e8d0e9a8354db5fbf7f5d79fc915ef34cda542faab5`，与镜像站 LFS oid 一致） | ✅ 无需登录 | **已下载并解压到 `/Volumes/data/toolchains/harmony/`，并用它完成真实构建** |
| `https://libsdl.org/harmonyos-devtools/commandline-tools-mac-arm64-6.1.1.280.zip`（SDL CI 镜像） | 较新的 6.1.1.280 命令行工具（2,025,336,267 字节） | ✅ HEAD 200 | 只探测了大小/可访问性，未下载（5.0.5.200 已够用） |
| `https://repo.harmonyos.com/npm/@ohos/hvigor`、`https://repo.harmonyos.com/ohpm/@ohos/hypium` | hvigor / ohpm 包元数据 | ✅ GET 可读（HEAD 会返回 401） | 验证 registry 可用；完整 SDK 不在 npm 上 |
| `https://repo.huaweicloud.com/openharmony/os/` | OpenHarmony 各版本 SDK 目录（5.0.0/5.0.1/…/6.1/7.0） | ✅ 可浏览 | 未使用（OpenHarmony SDK 不含 HarmonyOS 的 hvigor 工程模板与 HMS 工具链，命令行工具包已自带 SDK） |
| 华为开发者下载中心 / DevEco Studio GUI / 自动签名 / 模拟器 | DevEco Studio、签名证书与 Profile | ❌ 需要浏览器交互/华为开发者账号；模拟器随 DevEco Studio GUI 提供 | 未安装、未登录；因此没有签名、没有真机/模拟器运行 |

实际使用的命令行工具包内容（`command-line-tools-mac-arm64-5.0.5.200`）：

- `sdk/default`：**HarmonyOS 5.0.1 SDK，API 13**（`sdk-pkg.json`: version `5.0.1.106`）；自带 OpenHarmony native NDK（clang 15.0.4）、toolchains（hdc 3.1.0b、hap-sign-tool 等）。
- `hvigor` 5.10.3（`@ohos/hvigor` + `@ohos/hvigor-ohos-plugin`）、`ohpm` 5.0.10、内置 Node v18.20.1。

> 说明：该镜像包里的 SDK 是 API 13（5.0.1 Beta3）。`compatibleSdkVersion` 写的是 `"5.0.0(12)"`，即最低兼容 API 12；`compileSdkVersion` 写 `"5.0.1(13)"` 以匹配本机 SDK。用 API 12 的 DevEco 5.0.0 打开时把 `compileSdkVersion` 改为 `5.0.0(12)` 或删除该行即可。

### 6.2 已通过的检查

1. **真实 hvigor 构建（干净重建）**：`hvigorw clean` + `assembleHap` 退出码 0，`BUILD SUCCESSFUL`。仅有一条预期 WARN：`Will skip sign 'hos_hap'. No signingConfigs profile is configured in current project.`
   - `CompileArkTS` 通过（所有 `.ets` 编译为 `ets/modules.abc`）；
   - `BuildNativeWithCmake` / `BuildNativeWithNinja` 通过：OHOS clang 15.0.4（`--target=aarch64-linux-ohos`）把 `ink_napi.cpp` 与 `android/core/ink_core.cpp` 编译链接为 `libs/arm64-v8a/libink.so`（ELF aarch64，导入 `napi_*` 符号，导出 `RegisterInkModule` 与 `mathnote::ink::*` 符号）；
   - 产物 `entry/build/default/outputs/default/entry-default-unsigned.hap`（约 1.7 MB）内含 `libink.so`、`libc++_shared.so`、`modules.abc`、图标与资源。
2. **原生代码严格警告检查**：用生成的 OHOS 交叉编译命令（SDK clang 15.0.4）+ `-Wall -Wextra -Werror -fsyntax-only` 检查 `ink_napi.cpp` 与共享的 `ink_core.cpp`，均 0 警告通过。
3. **主机侧 NAPI 包装测试**：`tools/host_test/run_host_test.sh` 用假 NAPI 层运行真实 `ink_napi.cpp` + 真实 `ink_core.cpp`，**41 项检查全部通过**：模块注册名为 `ink`；单点/多点笔迹、Pen/Ballpoint/Fountain/Highlighter 输出与直接调用 `buildStrokeCommands` 的结果逐位一致；荧光笔单点输出 `Rect`、多点无圆形笔帽；空输入、尾部残缺点、越界 brush、0/NaN/过大 size 的回退；压力 0/0.06/0.5/1.0/1.5/-2.0 与核心一致；非数组/非数字参数抛出 `TypeError`。
4. **CodeLinter**（命令行工具自带）：0 error、0 warning、0 suggestion。
5. **验证日志**：`/Volumes/data/toolchains/harmony/build-logs/`（`hvigor-assembleHap-debug.log`、`codelinter.log` 等）。

### 6.3 未验证 / 已知限制

- **未在真机或模拟器上运行**：没有 HarmonyOS 设备/模拟器，也没有签名证书和 Profile；因此没有做 UI 交互、触摸/手写笔真实硬件压感、持久化、性能（高帧率下 live 重绘、大量笔迹时的 `@Prop` 数组复制）的运行时验证。
- **HAP 未签名**：`entry-default-unsigned.hap` 无法安装，需在 DevEco Studio 中自动签名或配置自有证书。
- **API 15+ 的 `TouchObject.pressure` 未使用**：为了兼容 API 12 与 API 13 SDK，当前只使用 `BaseEvent.pressure`（API 9+）与 `HistoricalPoint.force`（API 10+）。若某设备仅在 `TouchObject.pressure` 上报逐点压力，在 `Stylus.ets` 内补充（并调高 compileSdkVersion 到 15+）即可。
- **橡皮端/侧键**：ArkUI ArkTS 的 `SourceTool` 只文档化了 `Finger`/`Pen`（及鼠标/触控板/手柄），没有橡皮值；代码对原生 `SOURCETOOL_RUBBER=3` 做了防御性映射，但无法在真机验证其是否会被 ArkUI 上报。Pen Kit 的轻捏/双击事件从 API 19 才开始，基线 API 12 不含。
- **掌托防误触**：实现了「仅手写笔」开关、单活动指针、手写笔抢占手指、Cancel 丢弃未完成笔画；依赖系统会向被手写笔打断的手指发送 `Cancel`（文档行为），未在真机验证所有手掌姿态。

## 7. 后续建议

1. 在 DevEco Studio 5.0.1+ 打开 `harmony/`，配置自动签名，在带 M-Pencil 的 MatePad 上跑一遍第 5.1 节的验证清单。
2. 真机确认 `BaseEvent.pressure` 与 `HistoricalPoint.force` 的实际取值范围；若发现压力缺失，把 `compileSdkVersion` 提到 API 15+ 并在 `Stylus.ets` 的 `pressureForCurrentTouch` 中使用 `TouchObject.pressure`（按 65535 归一化）。
3. 可选增强（需更高 API 等级并单独适配）：Pen Kit `stylusInteraction` 轻捏/双击切换橡皮（API 19+，`ohos.permission.*` 见官方文档）；`StylusFrameBoost` 低时延（API 26+）；`tiltX/tiltY/rollAngle` 倾斜笔锋。
4. 性能优化：若长笔记中 `@Prop strokes` 深拷贝成为瓶颈，可改用 `@ObjectLink`/V2 状态管理或只传命令数组；live 笔迹可做增量渲染（目前每帧整条重算，典型单笔几百点足够快）。
5. 如希望把主机侧测试纳入 CI：`bash harmony/tools/host_test/run_host_test.sh` 不依赖 HarmonyOS 工具链；完整 HAP 构建可复用上面 `hvigorw` 命令。

## 8. 与其它平台的关系

- 共享核心：`/Volumes/data/mathnote/android/core/ink_core.cpp`、`ink_core.hpp`（由本模块 CMake 直接编译，不复制）。
- 参考实现：`android/app/src/main/cpp/jni_bridge.cpp`（命令流布局）、`android/app/src/main/java/cn/mathnote/NotebookController.kt`（笔记/历史语义）。
- 桌面端：`src/`、`electron/`（功能更全，本模块聚焦手写主干）。

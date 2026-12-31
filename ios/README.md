# MathNote for iOS / iPadOS

MathNote 的原生 iOS / iPadOS 客户端：面向 iPad 的手写数学笔记应用，支持 Apple Pencil 压感与防误触，同时适配 iPhone（竖屏 / 横屏）与 iPad 分屏。界面为浅色纸感风格（强调色 `#3b64dc`、白色卡片、暖灰桌面 `#e9e8e3`、中文界面），与桌面版设计语言一致。

- 手写画布是自研的 UIKit 视图，通过 `UIViewRepresentable` 包进 SwiftUI，**没有使用 PencilKit 的绘图模型**。
- 笔迹几何直接调用仓库里的共享 C++ 内核 `android/core/ink_core.cpp`（不复制、不分叉），由 Objective-C++ 桥接给 Swift。
- 工程文件 `MathNote.xcodeproj` 由 `project.yml` 经 XcodeGen 生成；`project.yml` 与生成结果都在本目录中。
- 最低系统 iOS 17.0，通用（iPhone + iPad），无任何第三方依赖、无网络请求。

---

## 功能

| 模块 | 说明 |
|---|---|
| 手写画布 | UIKit 自定义 `InkPageView`：`touchesBegan/Moved/Ended/Cancelled` + `coalescedTouches(for:)`，不丢高速采样点；`touch.type == .pencil` 识别 Apple Pencil |
| 压感 | Apple Pencil：`force / maximumPossibleForce` 夹紧到 `[0.05, 1]`，首采样点最低 `0.25`；抬笔（`touchesEnded`）时末点沿用前一点压力，避免收笔力归零造成细钩；手指 / 鼠标固定 `0.5` |
| 防误触（掌拒） | iPad 默认「仅 Apple Pencil 书写」：忽略 `.direct` 触摸的绘制，手指只滚动页面；同一时刻只允许一个活动触点（`activeTouch`），落笔期间锁定滚动；顶部工具栏与设置面板里都有「防误触 / 仅 Apple Pencil 书写」开关，可切换为手指书写 |
| 工具 | 压感笔、圆珠笔、钢笔、荧光笔（内核输出的平头多边形 / 矩形）、橡皮（整条擦除：对每个笔迹的采样点与线段做半径命中检测，命中即移除整条，可撤销） |
| 笔刷设置 | 每个笔刷独立记忆颜色与粗细；预设色板（笔类 5 色 / 荧光笔 5 色）+ 系统取色器自定义颜色；粗细滑块 + 细 / 中 / 粗预设；实时矢量预览；橡皮半径滑块；输入模式开关 |
| 撤销 / 重做 | 按笔记本隔离的历史栈（快照为 `pages + currentPageId`，最多 60 步）；支持笔迹提交、擦除、清空、增删页面的撤销 / 重做 |
| 页面 | 820 × 1160 文档坐标（类 A4 竖版）；新建页面、删除页面（至少保留 1 页）、切换页面、`第 x / y 页` 指示、自适应页面缩略图栏（真实小预览，可横向滚动，支持长按菜单删除） |
| 笔迹库 | 笔记本卡片网格（实时页面预览、页数 / 笔迹数 / 更新时间、「上次编辑」标记）；新建、打开、重命名、删除（带确认；删空后自动补一本空白笔记） |
| 自动保存 | 每次落笔 / 擦除 / 翻页 / 改页 / 撤销重做 / 重命名后立即写入 `Application Support/MathNote/` 的 JSON；启动时恢复全部笔记本与「上次编辑」标记；写入失败时顶部显示「保存失败，请检查设备存储空间」 |
| 布局 | 顶栏（返回笔记库、笔记名可点按重命名、撤销、重做、清空）；顶部画笔工具栏；横屏宽窗口使用左侧页面栏，其他窗口使用底部页面条；iPad 常规宽度显示工具中文标签与完整文字按钮，iPhone 紧凑宽度自动折叠为图标 |

### 交互速览

- **iPad（常规宽度）**：顶部工具栏显示图标 +「压感笔 / 圆珠笔 / 钢笔 / 荧光笔 / 橡皮 / 防误触」文字标签；右侧为颜色圆点 + 调节按钮，点开为 **popover**（非模态，点外部即关闭）。大屏可直接调色、调粗细。页面栏有「删除本页」「新建页面」。
- **iPhone（紧凑宽度）**：悬浮工具栏为图标按钮；点调节按钮弹出 **sheet**（半高、可下滑关闭）；页面条右侧为「…」菜单（新建页面 / 删除当前页），并保留缩略图条里的虚线「+」新建瓦片。
- **手指书写**：iPad 真机默认关闭（仅 Apple Pencil）；iPhone 与 **Simulator 构建**默认开启（模拟器无法产生 Pencil 触摸），可随时用「防误触」开关切换。开启手指书写后，单指绘制；双指拖动滚动页面（第二指落下的拖动会取消刚起笔的手指笔画）；若手指笔画中途 Apple Pencil 落下，则丢弃手指笔画改由 Pencil 书写。仅 Apple Pencil 模式下单指滚动。
- **空页提示**：空白页且未在落笔时显示「在纸面上书写」引导，在橡皮或设置面板打开时隐藏。

---

## 目录结构

```
ios/
├── README.md
├── project.yml                         # XcodeGen 工程描述（可重新生成 .xcodeproj）
├── MathNote.xcodeproj/                 # 已生成的 Xcode 工程（含共享 scheme "MathNote"）
├── MathNote/
│   ├── App/
│   │   ├── MathNoteApp.swift           # @main，注入 NotebookController / ToolSettings
│   │   └── RootView.swift              # 笔记库 <-> 编辑器切换
│   ├── Model/
│   │   ├── InkModels.swift             # InkBrush / InkStroke / NotePage / Notebook / NotebookSummary + 容错 Codable
│   │   ├── InkColor.swift              # 纯 Foundation 的 hex 归一化 / 解析（宿主可测）
│   │   ├── ColorHex.swift              # UIColor / SwiftUI Color 的 hex 扩展
│   │   ├── NotebookStore.swift         # Application Support 原子读写（workspace.json + 每本一个 JSON）
│   │   ├── NotebookController.swift    # 笔记库、当前页、撤销重做、canvasRevision、自动保存
│   │   ├── ToolSettings.swift          # 工具选择、每笔刷颜色/粗细、橡皮半径、手指书写开关（UserDefaults）
│   │   └── Theme.swift                 # 颜色、按钮样式、日期文案
│   ├── Ink/
│   │   ├── InkEngineBridge.h           # C 接口：MNInkCommand + MNInkBuildStrokeCommands()
│   │   ├── InkEngineBridge.mm          # Objective-C++ 包装：调用 mathnote::ink::buildStrokeCommands
│   │   ├── MathNote-Bridging-Header.h  # Swift 桥接头（仅引入 InkEngineBridge.h）
│   │   ├── InkRenderer.swift           # 命令 -> CGPath 填充、几何缓存、擦除命中检测
│   │   ├── InkCanvasView.swift         # LiveInkView / InkPageView（触摸与绘制）/ InkCanvasView（滚动容器）
│   │   └── InkCanvasRepresentable.swift# UIViewRepresentable 包装
│   ├── UI/
│   │   ├── LibraryView.swift           # 笔记库（卡片、预览、重命名、删除）
│   │   ├── EditorView.swift            # 编辑器（顶栏、画布、浮层、弹窗）
│   │   ├── ToolPalette.swift           # 悬浮工具栏 + 防误触开关 + popover
│   │   ├── ToolSettingsView.swift      # 笔刷设置面板（颜色 / 取色器 / 滑块 / 橡皮 / 输入模式）
│   │   ├── PageBar.swift               # 横屏侧栏或底部页面指示 + 缩略图条 + 新建 / 删除
│   │   ├── ThumbnailView.swift         # 页面缩略图（Core Graphics）与笔刷预览
│   │   └── SharedComponents.swift      # 提示条、顶栏按钮、卡片背景
│   └── Assets.xcassets/                # AccentColor (#3b64dc) + AppIcon（1024）
└── Tests/
    ├── BridgeHostTest.mm               # 宿主侧测试：ObjC++ 桥 == C++ 内核输出
    └── ModelHostTest.swift             # 宿主侧测试：持久化 / 撤销重做 / 页面 / 容错解码
```

共享内核文件位于仓库内、**不在 `ios/` 下**，由工程直接引用：

```
android/core/ink_core.hpp
android/core/ink_core.cpp
```

---

## 架构

### 1. 数据流与状态

```
SwiftUI (RootView / EditorView / PageBar / ToolPalette)
        │  @EnvironmentObject
        ▼
NotebookController (@Published)
  currentNotebook · summaries · canvasRevision · canUndo/canRedo · persistenceFailed · lastOpenedId
        │  commitPageStrokes(_:)        ▲  onCommit(strokes)
        ▼                               │
InkCanvasRepresentable ──► InkCanvasView (UIScrollView) ──► InkPageView (触摸 / 绘制)
                                  │                               └── LiveInkView（仅当前笔画）
                                  └── InkRenderer ──► MNInkBuildStrokeCommands ──► mathnote::ink::buildStrokeCommands
```

- **`canvasRevision` 只在外来修改时自增**：打开 / 切换笔记本、切页、增删页、清空、撤销、重做。画布据此（`pageKey + token`）从模型整体重载。
- **画布提交（落笔结束 / 擦除结束）不增加 `canvasRevision`**：画布已经画好了新状态，`commitPageStrokes` 只更新模型、历史、摘要并保存，避免「落笔 → SwiftUI 刷新 → 画布重载」的抖动与回环。
- 画布是触摸过程中的本地权威：一笔进行中只改 `InkPageView.liveStroke`，不触发任何 SwiftUI 状态更新（仅把「是否正在书写」异步通知编辑器用于隐藏空页提示）。
- 橡皮在拖动过程中本地即时移除整条笔迹并局部重绘；松手时一次性提交剩余笔迹；若手势被系统或双指滚动取消，则恢复原笔迹且不产生历史记录。
- 撤销 / 重做快照是 `[NotePage]`（写时复制，开销低）+ `currentPageId`，按笔记本 id 分开存储，仅保存在本次进程内（最多 60 步）。选择页面不算历史步骤，但快照会记录当时的页面，所以撤销一笔时也会回到落笔那一页。

### 2. 手写画布（UIKit，非 PencilKit）

- **`InkPageView`**：直接处理 UIKit 触摸。
  - `touchesBegan`：若已有活动触点直接忽略（掌拒）；同一事件里优先挑 `.pencil`；仅当允许手指书写且只有单指时接受手指；否则放行给 `UIScrollView` 处理滚动。
  - `touchesMoved` / `touchesEnded`：移动时对活动触点调用 `event.coalescedTouches(for:)`，逐点取 `preciseLocation(in:)`，同时再补一次当前 `touch`（距离过滤去重，阈值 0.2 文档单位），确保不丢采样。压力取 `force / maximumPossibleForce`（首点 `max(0.25, ·)`，夹紧 `[0.05, 1]`），非 Pencil 固定 `0.5`。`touchesEnded` 不消费抬起瞬间的 coalesced 采样（此时 `force` 正塌缩到 0），只把末点位置以「前一点的压力」追加，避免每笔收尾出现细钩。不启用 predicted touches（未做预测预览）。
  - `touchesCancelled`：丢弃进行中的笔画；橡皮则回滚。
  - 单活动触点（`activeTouch`）保证一支 Pencil 书写时其他手指 / 手掌不会落笔。
- **坐标与清晰度**：模型坐标永远是 820 × 1160 文档单位。`InkPageView.frame` 是按屏幕缩放后的页面（宽 = 视口宽 − 两侧留白），`renderScale = frame.width / 页面宽`；`draw(_:)` 先 `ctx.scaleBy(renderScale)` 再以 Core Graphics 矢量填充，因此图层 backing store 正好等于「屏幕点 × 屏幕倍率」，Retina 下 1:1 清晰；旋转 / 分屏改尺寸后按新倍率整体重绘。
- **两层渲染**：
  - `InkPageView`（不透明，白纸 + 已提交笔迹）：只在该笔 / 本次擦除的脏矩形内局部重绘（`setNeedsDisplay(rect)`），并用累计脏区并集确保同一帧内多次失效不残留旧像素；首次显示、换页、改缩放时整体重绘。
  - `LiveInkView`（透明子视图，位于最上层）：只画当前活动笔画，每次只失效「上一状态 ∪ 新状态」的脏区，因此书写时不会重光栅化已提交内容。
- **渲染规则**（`InkRenderer`）：
  - 所有命令来自 `mathnote::ink::buildStrokeCommands`：`MoveTo(1) / LineTo(2) / Close(3)` 组成笔迹轮廓多边形；`Circle(4)` 为两端圆帽（非荧光笔）；`Rect(5)` 用于荧光笔单点。
  - 压感笔 / 钢笔 / 圆珠笔：一条不透明填充（轮廓一次、圆帽一次，避免非零环绕规则在重叠处打洞）；圆珠笔宽度恒定、压感笔与钢笔画宽随压力变化，均由内核 `pressureToWidth` 决定（`size` 直接乘入内核线宽）。
  - 荧光笔：内核输出平头多边形（无圆帽），以 `alpha = 0.45` 一次性填充，自相交不叠深；单点为竖直矩形。
  - 粗细定义全部复用内核 `styleFor`（压感笔 1.2–5.4、圆珠笔 2.0、钢笔 0.8–5.0、荧光笔 14.0，均乘以 `size`）。
- **几何缓存**：`StrokeGeometryCache`（`NSCache`，数量上限 900、总代价上限 32 MB）按 `id + tool + size + 点数 + 首尾点` 缓存每条已提交笔迹的命令数组与包围盒；实时笔画不入缓存，每次直接调内核。
- **滚动 / 防误触**：`InkCanvasView` 是 `UIScrollView` 子类，页面按宽度适配（fit page width），高度超出视口时纵向滚动；页面可完整显示时在画布内居中。横向不滚动。`panGestureRecognizer.allowedTouchTypes` 限定为 `.direct`（Pencil 永远不触发滚动）。**Apple Pencil 落笔期间禁用 `panGestureRecognizer`** 并停止惯性减速，手指 / 手掌无法带着页面滑动。仅 Pencil 模式单指滚动；允许手指书写时 `minimumNumberOfTouches = 2`，单指绘制（不锁滚动），双指拖动进入滚动时系统向画布发送 `touchesCancelled`，丢弃刚起笔的手指笔画并照常滚动。手指笔画进行中若 Apple Pencil 落下，会丢弃手指笔画并立即可靠地切换为 Pencil 笔画。滚动期间的 `layoutSubviews` 不会改写 `contentOffset`，保留橡皮筋回弹。
- **橡皮**：`InkRenderer.hitTest` 先做包围盒剪枝，再对每条笔迹的连续点对做「点到线段距离 ≤ 橡皮半径 + 笔宽余量（荧光笔 7·size，其余 2.7·size）」检测（单点笔迹按点距离），命中即整条移除并累积脏区重绘。

### 3. 共享 C++ 内核复用

- `ios/project.yml` 的 `sources` 直接引用了 `../android/core`（`includes: [ink_core.cpp, ink_core.hpp]`），生成的 `project.pbxproj` 里 `ink_core.cpp` 位于 `MathNote` target 的 Sources 构建阶段，文件引用指向 `../android/core/ink_core.cpp`，没有任何拷贝。
- `HEADER_SEARCH_PATHS = $(SRCROOT)/../android/core`，`CLANG_CXX_LANGUAGE_STANDARD = gnu++17`、`CLANG_CXX_LIBRARY = libc++`。
- **桥接层**：
  - `InkEngineBridge.h`（纯 C / Foundation，可被 Swift 桥接头引入）：定义与 C++ `mathnote::ink::Command` 对应的 `MNInkCommand { int32 type; double values[4]; }`（`int32 + 4×double`，与内核命令一一对应）以及
    `NSData *MNInkBuildStrokeCommands(const double *points, NSUInteger pointCount, int32_t brush, double size)`。
  - `InkEngineBridge.mm`（Objective-C++）：把 Swift 打包好的 `[x, y, pressure, timestamp] × n` 转成 `mathnote::ink::Stroke`（`Brush` 枚举原始值 0–3 与 Swift `InkBrush` 完全一致），调用 `mathnote::ink::buildStrokeCommands(stroke)`，再把 `std::vector<Command>` 逐项复制成 `MNInkCommand` 数组放进 `NSData` 返回（过滤 NaN 点、非法 brush / size 兜底）。
  - Swift 侧 `InkRenderer.rawCommands` 用 `loadUnaligned` 把 `NSData` 还原成 `[MNInkCommand]`。整条链路上不做任何几何计算，方向、线宽、Catmull-Rom 平滑全部来自共享内核。
- **与桌面版的已知差异**：桌面 `src/ink/render.ts` 的荧光笔透明度是 `0.35`、且支持自定义压力曲线；本移植按 iOS 产品要求把荧光笔透明度设为 `0.45`，压力曲线使用内核固定参数（`ink_core.cpp` 的 `styleFor / pressureToWidth`）。

### 4. 持久化

存储位置：`Application Support/MathNote/`（首次启动自动创建 `Notebooks/`）。

```
Application Support/MathNote/
├── workspace.json              # 顺序 + 上次打开的笔记本
└── Notebooks/<notebook-id>.json  # 每本笔记一个完整 JSON
```

`workspace.json`：

```json
{
  "version": 1,
  "notebookOrder": ["<uuid>", "..."],
  "lastOpenedId": "<uuid or omitted>",
  "savedAt": 1766800000.0
}
```

`Notebooks/<id>.json`（键按字母序输出，便于 diff / 人工排查）：

```json
{
  "id": "<uuid>",
  "name": "数学分析",
  "createdAt": 1766800000.12,
  "updatedAt": 1766801234.56,
  "currentPageId": "<page-uuid>",
  "pages": [
    {
      "id": "<page-uuid>",
      "width": 820,
      "height": 1160,
      "strokes": [
        {
          "id": "<stroke-uuid>",
          "tool": "fountain",
          "color": "#1f2a44",
          "size": 1.2,
          "points": [
            { "x": 120.5, "y": 240.25, "pressure": 0.25, "timestamp": 0.0 }
          ]
        }
      ]
    }
  ]
}
```

- `tool` 为字符串 `pen / ballpoint / fountain / highlighter`；解码时同时兼容整数 `tool` 与旧字段 `brush`（Android 端风格），颜色统一归一化成小写 `#rrggbb`。
- `timestamp` 是 `UITouch.timestamp`（系统启动以来的秒数，与压力一起参与内核插值接口但内核当前只使用 `x/y/pressure`）。
- 解码容错：单条损坏笔迹或损坏页面会被跳过而不是让整本笔记失效；缺省字段、非法 `currentPageId`、空页面列表都会回退到安全值；重复的笔迹 / 页面 `id`（例如手工合并的 JSON）会保留数据并给后续重复项重新分配 UUID。
- 所有写入用 `Data.write(options: .atomic)`；任何保存异常都会置 `persistenceFailed = true` 并在界面显示错误条。

---

## 构建

环境：macOS arm64、完整 Xcode（本机为 `/Applications/Xcode.app`，Xcode 27.3，iOS 27.3 SDK）。命令行默认 `xcode-select` 指向 CommandLineTools，所以**所有 `xcodebuild` / `xcrun` 前都要设置**：

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

工程已生成并随目录提供（`ios/MathNote.xcodeproj`，共享 scheme `MathNote`，无第三方包）。直接构建：

### 模拟器（Debug，通用 Simulator 目标，不需要模拟器运行时可编译）

```bash
cd /Volumes/data/mathnote
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project ios/MathNote.xcodeproj \
  -scheme MathNote \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /Volumes/data/toolchains/ios/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build
```

### 真机（Release，通用 iOS 设备目标，不签名编译）

```bash
cd /Volumes/data/mathnote
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project ios/MathNote.xcodeproj \
  -scheme MathNote \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /Volumes/data/toolchains/ios/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build
```

真机安装运行需要在 Xcode 里打开 `ios/MathNote.xcodeproj`，选中 `MathNote` target → Signing & Capabilities → 选择自己的 Development Team（必要时改 `PRODUCT_BUNDLE_IDENTIFIER`），或命令行传入 `DEVELOPMENT_TEAM=<TEAM_ID>` 并去掉 `CODE_SIGNING_ALLOWED=NO`。

### 重新生成 Xcode 工程（可选）

`project.yml` 是工程定义的唯一来源。生成工具 XcodeGen 2.49.1 已下载到 `/Volumes/data/toolchains/ios/`（未安装到系统 / Homebrew），需要装新文件或改构建设置后执行：

```bash
cd /Volumes/data/mathnote/ios
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  /Volumes/data/toolchains/ios/xcodegen/bin/xcodegen generate --spec project.yml --project .
```

> 注意要用 `/Volumes/data/toolchains/ios/xcodegen/bin/xcodegen` 实际二进制路径，而不是 `bin/xcodegen` 符号链接，否则 XcodeGen 找不到同目录的 `share/xcodegen` 设置预设。

---

## 运行步骤

> **本机限制**：这台机器只安装了 iOS 27.3 SDK，**没有安装任何 Simulator runtime 与模拟器设备**（`xcrun simctl list runtimes` / `devices` 均为空），所以本目录的验证只做到「面向 generic iOS Simulator / generic iOS 设备编译链接成功 + 宿主侧逻辑测试」，**没有在模拟器或真机上实际启动过 UI、也没有用 Apple Pencil 真机试写**。

### 在模拟器里运行（安装 runtime 之后）

1. 安装 iOS Simulator runtime（二选一）：
   - Xcode → Settings… → Components（或 Platforms）→ 下载 iOS 27.x Simulator；
   - 或命令行：`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -downloadPlatform iOS`（数 GB）。
2. 创建并启动 iPad 模拟器（示例）：

   ```bash
   export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
   xcrun simctl list devicetypes | grep -i ipad        # 选一个机型，如 iPad Pro 13-inch (M4)
   xcrun simctl create "MathNote iPad" "<iPad-device-type-identifier>" "<iOS-runtime-identifier>"
   xcrun simctl boot "MathNote iPad"
   open -a Simulator
   ```

3. 针对该模拟器构建并安装启动：

   ```bash
   xcodebuild -project ios/MathNote.xcodeproj -scheme MathNote -configuration Debug \
     -destination 'platform=iOS Simulator,name=MathNote iPad' \
     -derivedDataPath /Volumes/data/toolchains/ios/DerivedData \
     CODE_SIGNING_ALLOWED=NO build
   xcrun simctl install booted \
     /Volumes/data/toolchains/ios/DerivedData/Build/Products/Debug-iphonesimulator/MathNote.app
   xcrun simctl launch booted cn.mathnote.ios
   ```

   或者直接 `open ios/MathNote.xcodeproj`，在 Xcode 中选择模拟器后 ⌘R。

4. 模拟器没有 Apple Pencil，触摸是 `.direct`：**Simulator 构建默认「允许手指书写」**（`#if targetEnvironment(simulator)`），打开即可用鼠标 / 触控板直接写；工具栏上的「防误触」按钮可切回仅 Pencil 模式（切回后鼠标不能写字但可拖动滚动）。

### 在 iPad / iPhone 真机上运行

1. `open ios/MathNote.xcodeproj`，选中 `MathNote` target → Signing & Capabilities → 选择 Team（或改 bundle id）。
2. 用数据线或无线连接已开启开发者模式的 iPad / iPhone，选择设备后 ⌘R。
3. iPad 真机首次启动默认开启防误触（仅 Apple Pencil 可书写，手指滚动页面）；需要手指书写时点悬浮工具栏的「防误触」按钮，或在设置面板打开「仅 Apple Pencil 书写」开关的反向状态。防误触生效时，Apple Pencil 书写过程中手掌 / 手指不会落笔也不会滚动页面。

---

## 验证

以下命令均在本机实际执行并通过（2026-12-28，`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`）：

| 检查 | 命令 | 结果 |
|---|---|---|
| Simulator Debug 构建 | 见上方「模拟器（Debug…）」 | `** BUILD SUCCEEDED **`（0 error；唯一 warning 是 Xcode 的 `appintentsmetadataprocessor: Metadata extraction skipped, no AppIntents.framework dependency found`） |
| Device Release 构建 | 见上方「真机（Release…）」 | `** BUILD SUCCEEDED **`，产出 `Release-iphoneos/MathNote.app/MathNote`（arm64，约 1.6 MB） |
| 桥接层宿主测试 | 见下 | `Bridge host test passed (all checks)` |
| 共享内核自带测试 | 见下 | `C++ ink core tests passed` |
| 模型 / 持久化宿主测试 | 见下 | `Model host test passed (all checks)` |

宿主侧测试（都输出到 `/Volumes/data/toolchains/ios/bin/`，不写入 `android/`）：

```bash
cd /Volumes/data/mathnote/ios
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

# 1) ObjC++ 桥：逐命令对比 MNInkBuildStrokeCommands 与直接调用 mathnote::ink::buildStrokeCommands
xcrun clang++ -std=c++17 -fobjc-arc -framework Foundation \
  -I../android/core -IMathNote/Ink \
  MathNote/Ink/InkEngineBridge.mm ../android/core/ink_core.cpp Tests/BridgeHostTest.mm \
  -o /Volumes/data/toolchains/ios/bin/bridge_host_test
/Volumes/data/toolchains/ios/bin/bridge_host_test

# 2) 内核自带测试（编译到工具链目录，不在 android/ 下产生文件）
xcrun clang++ -std=c++17 -O2 -Wall -Wextra -pedantic -I../android/core \
  ../android/core/ink_core.cpp ../android/core/tests/ink_test.cpp \
  -o /Volumes/data/toolchains/ios/bin/ink_test
/Volumes/data/toolchains/ios/bin/ink_test

# 3) 纯 Foundation 模型层：首次启动、命名、自动保存 JSON 字段、撤销重做、分页、重载恢复、容错解码
mkdir -p /Volumes/data/toolchains/ios/tmp
cp Tests/ModelHostTest.swift /Volumes/data/toolchains/ios/tmp/main.swift
xcrun swiftc -swift-version 5 \
  MathNote/Model/InkModels.swift MathNote/Model/InkColor.swift \
  MathNote/Model/NotebookStore.swift MathNote/Model/NotebookController.swift \
  /Volumes/data/toolchains/ios/tmp/main.swift \
  -o /Volumes/data/toolchains/ios/bin/model_host_test
/Volumes/data/toolchains/ios/bin/model_host_test /Volumes/data/toolchains/ios/tmp/model_store_out
```

**已验证**

- 两套 SDK（iphonesimulator 的 arm64 + x86_64，iphoneos 的 arm64）都能完整编译 Swift、Objective-C++ 桥、`android/core/ink_core.cpp` 并链接成 `.app`；资源目录编译出 AppIcon 与 AccentColor。
- 桥接输出与 C++ 内核逐命令一致；压感笔两端圆帽、荧光笔无圆帽、荧光笔单点为竖直 `Rect`、空 / NaN 输入安全。
- 模型层单元级行为：首启默认笔记本、唯一命名、提交不增加 `canvasRevision` 而撤销 / 重做 / 清空 / 换页 / 增删页增加、撤销重做与分页、删到最后一页保护、60 步历史上限、按笔记本隔离历史、JSON 字段与落盘 / 重载完全一致、Android 风格字段容错、损坏笔迹 / 页面被跳过、删空后自动补空白笔记本。
- 生成的 `Info.plist` 中 `CFBundleDisplayName = MathNote`、`CFBundleIdentifier = cn.mathnote.ios`、`MinimumOSVersion = 17.0`、`UIDeviceFamily = [1, 2]`、`UIRequiresFullScreen = false`。

**未验证（受环境限制）**

- 未在模拟器 / 真机上启动 UI：界面排版、转场、popover / sheet 表现、缩略图观感均未经过运行时目视确认。
- 未用 Apple Pencil 真机试写：压感手感、coalesced touches 的实际采样率、掌拒与滚动冲突、240 Hz 下的实时渲染帧率未实测。
- 未跑真机签名 / 安装；未做 Instruments 性能与内存测量。

---

## 已知限制与说明

- **无缩放**：只做「按页宽适配 + 纵向滚动」，不支持双指缩放 / 平移，也没有页面横滑翻页（用页面缩略图栏或新建 / 删除切换）；iPad 横屏时页面会较高，需要纵向滚动浏览整页。
- **不使用 predicted touches**：只消费 `coalescedTouches`，未做预测笔迹的临时预览（笔尖到光标延迟未优化）。
- **橡皮为整条擦除**：不是像素级 / 部分擦除；半径范围 8–44 文档单位；撤销可恢复。
- **手指书写 + 双指滚动的瞬时反馈**：允许手指书写时，第一指落下会立即起笔（或开始擦除），第二指拖动被 `UIScrollView` 识别为滚动后系统取消触摸，本次手指笔画被丢弃 / 擦除被回滚（只重绘被擦区域），不产生历史记录；起笔到取消之间可能有极短暂的笔迹或笔迹消失闪现。这是系统手势识别的固有行为；仅 Apple Pencil 模式下不存在此现象。
- **撤销栈仅进程内有效**：按需求以快照保存整本笔记的 pages（上限 60 步），重启应用后清空；撤销栈不持久化，也不跨笔记本合并。
- **自动保存是主线程同步原子写**：每次落笔结束、擦除结束或结构修改后立即 `JSONEncoder`（prettyPrinted）+ 原子写。普通笔记本（几十到几百笔）在毫秒级；若单页有极大量笔迹，落笔收笔时可能有可感知的保存停顿，尚未做后台队列 / 增量持久化。
- **启动落在笔记库**：恢复全部笔记本与「上次编辑」标记，但不会自动进入上次打开的笔记本；需在笔记库点开。
- **单窗口**：iPhone / iPad 单窗口 `WindowGroup`，不支持多窗口同时打开同一本笔记；多任务分屏下各自进程独立读写各自容器。
- **文件格式为 iOS 专用 JSON**：字段与 Android / 桌面版接近（`tool` 字符串 + 兼容读取整数 / `brush`），但不是桌面 `.mnote` zip，也没有导入 / 导出 UI、PDF 背景批注、AI 面板、套索 / 框选、云同步；这些桌面功能未在本移植中实现。
- **触控板 / 鼠标**：`indirectPointer` 按手指处理（仅允许手指书写模式可画，压力 0.5）；不支持 Pencil 悬停 / 轻捏 / 双击手势（也不做工具环）。
- **橡皮模式下的手指**：仅 Pencil 模式下橡皮也只能用 Pencil 操作；需要手指擦除时请先关闭「防误触」。
- **页面为纯白纸**：没有横线 / 方格 / PDF 背景；页面尺寸固定 820 × 1160（解码时允许其它尺寸并按比例适配）。
- **高亮透明度**：`0.45`（桌面版为 `0.35`），按 iOS 需求设定。
- **缩略图加粗**：纯预览用途，按缩放比例临时放大小笔迹的 `size` 让 30–40 pt 的小图仍可辨认；不修改任何存储数据。
- **无 Xcode 测试 target**：测试是 `ios/Tests/` 下的宿主侧可执行测试（需 macOS 主机编译运行），没有 XCTest / UI Test target；没有做模拟器运行时测试（本机无 runtime）。
- **App 图标与设置**：仅在 `ios/` 内提供静态资源，未做多语言本地化（文案为简体中文硬编码），未做深色模式（强制浅色纸感主题）。

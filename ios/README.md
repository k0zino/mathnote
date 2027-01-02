# MathNote for iPadOS / iOS

SwiftUI 笔记库与工具栏、UIKit 书写画布、Core Graphics PDF 渲染。面向 iPad，支持 iPhone。最低 iOS 17，应用标识 `cn.mathnote.ios`。通用用法见[从阅读到追问](../README.md#从阅读到追问)。

## 在 iPad 上使用

- 从笔记库导入 PDF，或新建空白笔记。单份 PDF 上限为 200 MB 和 2000 页，加密文件请先解锁。点击左上角页面图标可以直接跳到某一页。
- **首次使用**：iPad 默认开启「仅 Apple Pencil」，单指上下滚动，双指可以同时移动、缩放。模拟器里可以关闭该开关，改用鼠标模拟手指书写。iPhone 默认允许手指写，已有的选择会保留。窄分屏下开关在「更多」里。
- 页面连续排列。可以停在两页之间，在任一页落笔、擦除或圈题。从最后一页底部继续上拉，看到提示后松手新增空白页。正常滚动、取消手势和捏合都不会自动加页。
- 顶栏可选压感笔、圆珠笔、钢笔、荧光笔和整笔橡皮，再点当前工具调整参数。各支笔分别记忆颜色与粗细。「纸张与缩放」提供白纸、白色方格、淡黄方格、适宽、整页和最高 800% 缩放。纸张样式只作用于空白页。
- 点「圈选提问」，手指或笔均可圈选；沿对角线直拖可框选。预览题干与笔迹后发送。点回答的页码回到原题，点「在旁聊追问」单独讨论这一步。圈选完成后会恢复原来的输入方式。「更多 → 跳转到页码」可直接输入页码定位。
- AI 在笔记右边。拖动竖向分隔条调整宽度，双击恢复默认宽度。笔记可拉至整个窗口；用顶栏短滑杆找回对话。横向空间达到 920 pt 时，「更多」里可以切换三栏同屏。滑杆拖动时跟手，松手靠近笔记齐左、双栏右缘齐右、旁聊齐右或主对话左缘齐左（窄分屏常见）会自动吸附，转屏后依然贴边；三栏各带 16 pt 圆角与 1 pt 描边，栏间距与外留白均为 12 pt。图标由 `AppIcon.icon`（Icon Composer Liquid Glass 分层）提供，Xcode 同时派生旧系统 PNG。

## 工程结构

| 文件 | 职责 |
|---|---|
| `App/MathNoteApp.swift`、`Model/Theme.swift` | 用 CoreText 注册随包的 Adwaita Sans，按 Dynamic Type 缩放；中文和 SF Symbols 沿用系统字形 |
| `UI/LibraryView.swift`、`UI/EditorView.swift` | 文件选择、笔记搜索、原生工具栏、输入模式和页面操作 |
| `UI/PanoramaWorkspace.swift`、`Model/Panorama.swift` | 笔记、主对话、旁聊的分栏、调宽、滑杆位置和辅助功能 |
| `Ink/InkCanvasView.swift`、`Model/PaperStack.swift` | 连续滚动、可见纸张复用、触控分发、缩放定位和局部重绘 |
| `Ink/PDFPaper.swift` | 文件复制和校验、裁切框与旋转处理、选区合成 |
| `Model/NotebookController.swift`、`Model/NotebookStore.swift` | 当前笔记、历史、页面定位和原子保存 |
| `Model/StudyAssistant.swift`、`UI/StudyPanel.swift` | Keychain、HTTPS 请求、独立会话、选区预览和原题链接 |

### 书写和阅读

整个笔记共用一个 `UIScrollView`。`PaperStack` 保存页面累计高宽比，二分查找可见页。页间距固定在 12 pt；捏合结束时按最后一次双指中心校正，包括中心位于页缝的情况。缩放或调整窗口大小时，原稿和笔迹始终按同一份页面坐标定位。

每张可见的 `PaperSheet` 都有独立的 PDF 预览、局部清晰图和墨迹层。高倍率下停稳后按视口补绘，单张细节图限制为约 500 万像素。滚动时更新当前页，停稳后记录页 ID；点击缩略图才执行显式跳页。撤销作用于上一次编辑的纸张，目标页仍在屏幕内时保留当前视角。

`UITouch` 和 `coalescedTouches(for:)` 提供压感与合并采样。手写笔优先，触摸取消会丢弃未完成笔画或恢复擦除前的数据。`UIPencilInteraction` 遵循系统的双击或轻捏偏好，可切换橡皮、上一工具、颜色或笔触设置。轻捏回调需要 iOS 17.5 及支持该手势的硬件。

`Ink/InkEngineBridge.mm` 将 `[x, y, pressure, timestamp]` 传给共享的 [`android/core/ink_core.cpp`](../android/core/ink_core.cpp)，将 `MNInkCommand` 数组交给 Swift 绘制。Xcode 工程直接引用共享源文件，移动工程时要保留相对路径。

### 数据和凭据

```text
Application Support/MathNote/
├── workspace.json          # 顺序和上次打开的笔记 ID
└── Notebooks/
    ├── <id>.json           # 名称、纸张、当前页、页面尺寸、PDF 引用与笔迹
    └── <id>.pdf            # 导入时生成的本地副本
```

- 空白页使用 820 × 1160 文档坐标。PDF 页保存文档 UUID 和从 0 开始的原页索引，插入空白页、删页或撤销后仍能找到原稿。删除整本笔记时清理相应的 PDF 副本。
- 笔迹保存 `id`、`tool`、`color`、`size` 和采样点。可读取早期的整型 `tool` 或 `brush`。笔记和索引采用原子写入，每本笔记在内存保留最多 60 步撤销历史。笔具参数保存在 `UserDefaults`。大量笔迹的同步保存耗时仍需真机评估。
- 在 AI 栏填写兼容 OpenAI Chat Completions 的 HTTPS 地址、图片模型名和 API Key。密钥存入本机 Keychain，按接口地址匹配；清空密钥并保存即可移除。请求使用临时 `URLSession` 并拒绝重定向。
- 发送时只附输入框当前显示的选区及有限文字上下文。对话、草稿和选区不写入笔记，详见[AI 设置与隐私](../README.md#ai-设置与隐私)。字体许可随包提供，见 [`Adwaita-OFL.txt`](./MathNote/Fonts/Adwaita-OFL.txt)。

## 构建与运行

已在 Apple Silicon、Xcode 27.3 和 iOS 27.3 SDK 下构建。共享 scheme `MathNote` 已提交，直接打开 `ios/MathNote.xcodeproj` 即可。新增源文件或资源时按 [`project.yml`](./project.yml) 更新并在 `ios/` 下运行 `xcodegen generate`。

以下命令从仓库根目录执行：

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
npm run test:ios

xcodebuild -project ios/MathNote.xcodeproj -scheme MathNote \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$TMPDIR/MathNoteSimulator" build

xcodebuild -project ios/MathNote.xcodeproj -scheme MathNote \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$TMPDIR/MathNoteDevice" CODE_SIGNING_ALLOWED=NO build
```

在 Xcode 中安装相应 Simulator runtime 并创建 iPad。选择该模拟器运行，或用 `xcrun simctl list devices available` 找到 UDID 后安装 Debug 模拟器产物：

```bash
device="替换为模拟器 UDID"
xcrun simctl bootstatus "$device" -b
open -a Simulator
xcrun simctl install "$device" "$TMPDIR/MathNoteSimulator/Build/Products/Debug-iphonesimulator/MathNote.app"
xcrun simctl launch "$device" cn.mathnote.ios
```

未签名 Release 只用于检查设备目标编译。真机运行请在 **Signing & Capabilities** 选择自己的开发团队和可用的 bundle ID。

## 验证范围

- `npm run test:ios` 在 macOS 上检查 Objective-C++ 命令流、Swift 笔记读写、历史恢复、混合尺寸页面、缩放锚点和分栏布局。无需模拟器。
- iPad Pro 11 英寸模拟器的独立测试应用验证了横屏、竖屏、窄分屏、带 101 笔的笔记、手指圈题后单指滚动、两页同时书写、500 页 PDF 末端增页和撤销、原题定位、主对话及旁聊。AI 回答来自本地模拟服务。
- 物理 Apple Pencil 的压感、真实掌拒、书写延迟、双击和轻捏，以及真实模型的图像理解与解题效果，仍需设备和账号实测。

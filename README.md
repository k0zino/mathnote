# MathNote

<p align="center">
  <img src="packaging/icon.svg" width="104" height="104" alt="MathNote 图标">
</p>

<p align="center">纸面手写 · 连续 PDF · 圈选提问 · 常驻旁聊</p>

在平板上连续读 PDF、手写推导、圈出一道题问 AI。答案留在纸张旁边，遇到某一步看不懂，可以另开旁聊追问，再点页码回到原题。

## 从阅读到追问

1. 在笔记库**导入 PDF**，或新建一本空白笔记。上下滚动可以停在任意页缝，两张露出的纸都可以直接写、擦、圈选。左上角的缩略图可快速跳页。
2. 平板首次使用默认**仅手写笔**。单指上下滚动，双指可以同时捏合缩放和移动纸张。没有笔时，关闭「仅手写笔」（iPad 为「仅 Apple Pencil」）即可用手指写字。已有输入偏好会保留。
3. 从顶栏选笔，再点当前笔调整颜色和粗细。「纸张与缩放」可选白纸、白色方格、淡黄方格，适用于空白页和新增页，保留 PDF 原稿。在最后一页继续上拉，看到松手提示后放开可加一页；普通滚动和惯性滑动不会加页。
4. 点**圈选提问**，用手指或笔圈出题目和批注。平板上沿对角线直拖可框选。核对输入框中的选区，补充要求，点发送。选区完成后恢复原来的书写或滚动方式。
5. 点回答下的**在旁聊追问**，引用这一轮问答；也可以在「更多 → 旁聊」中独立提问。点带页码的链接可以回到原题位置，移除输入框里的图片后链接仍然可用。

### 分栏和纸张分别怎么调

| 目的 | 操作 |
|---|---|
| 边看答案边放大左侧笔记 | 向右拖动两栏之间的短竖线。对话缩到最小宽度后还能继续拖，直到笔记占满窗口。双击分隔条恢复默认宽度。 |
| 只放大公式或图形 | 双指缩放，或点「纸张与缩放」里的 `＋` / `−`，最高 800%。「适宽书写」和「显示整页」可快速复位。 |
| 在笔记、主对话、旁聊之间移动 | 打开 AI 助手，轻点或拖动顶栏的短滑杆。三栏在同一条横向工作区内，拖动时实时跟手，松手靠近栏边会自动吸附贴边；停在中间时保留原位。 |
| 三栏一起看 | 宽窗口下选择「更多 → 三栏同屏」。拖动顶栏滑杆可回到全景滚动。窄分屏下可通过滑杆或菜单直接切到需要的一栏。 |

### 吸附与栏框

- **松手才吸附，拖动不抢手感**：按住滑杆时视角连续跟随手指；松手位置落在某个吸附点附近（吸附半径为行程的 7%，限制在 24–48 单位）时会用约 0.22 秒缓动贴齐。可选吸附点包括左端笔记齐左、笔记与主对话双栏右缘齐右、右端旁聊齐右，以及行程范围内的「主对话左缘齐左」（常见于窄分屏）。距离小于 2.4 倍吸附半径的候选点会自动合并，不会互相抢位置。
- **旋转、缩放窗口后仍贴边**：吸附后记录的是目标栏边而不是屏幕比例，转屏或调整窗口宽度后依然贴齐；自由停在中间的位置则按比例保留。在桌面与 iPad 的自定义细线滑杆上，拖到吸附范围内时圆心会出现一颗主题色小点，提前提示松手即吸齐。
- **等间距、圆角与描边**：打开 AI 后，笔记、主对话、旁聊各自带一圈 1px 纯色细描边和 16 单位圆角；栏与栏之间间距固定 12 单位，四周到安全区边缘的内边距同为 12 单位。栏内布局、纸张上下滚动和页缝停靠不受横向移动影响。
- **桌面横移**：纸面底部不再常驻横向滚动条，仍可用触控板横向手势或按住 `Shift` 滚动滚轮左右平移纸张。

## 平台支持

| 平台 | 目录 | 状态 | 说明 |
|---|---|---|---|
| Android | [`android/`](./android/README.md) | API 35 平板模拟器、Debug APK | Kotlin、Compose Material 3、`PdfRenderer`、Android Keystore |
| iPadOS / iOS | [`ios/`](./ios/README.md) | iPad Pro 11 英寸模拟器、未签名设备目标编译 | SwiftUI、UIKit、Core Graphics PDF、Keychain |
| HarmonyOS | [`harmony/`](./harmony/README.md) | MatePad Pro 6.1.1 模拟器、未签名 HAP | ArkTS、ArkUI、PDF Kit、Asset Store Kit |
| macOS / Linux / Windows | 根目录、`src/`、`electron/` | 已在 macOS arm64 打包运行；本轮未测 Linux / Windows | Electron、React、PDF.js、Markdown、KaTeX、流式回答 |

三端原生应用直接编译共享的 [`android/core/ink_core.cpp`](./android/core/ink_core.cpp)，各自管理本地笔记并自动保存。桌面版使用 TypeScript 笔迹引擎和 `.mnote` 文件。设计沿革见 [PLAN.md](./PLAN.md)。

## AI 设置与隐私

- **平板**：打开 AI 助手 → 设置，选择 OpenAI、通义千问、智谱，或填写兼容 OpenAI Chat Completions 的 **HTTPS** Base URL、模型名和 API Key。例如 `https://api.openai.com/v1`，应用会追加 `/chat/completions`。圈题需要支持图片的模型。服务商的模型权限、费用和数据政策各不相同。
- **发送前**：导入、阅读、手写和生成选区都在本地完成。选区会合成 PDF 题干和笔迹，套索外的内容被遮掉。发送前可预览、移除或重选。图片留在输入框时，下次发送仍会附上；只想发文字时先移除图片。
- **发送时**：提交本次问题、当前附件及最近最多 3 轮文字；引用主对话时，旁聊提交引用的那一轮及最近最多 2 轮旁聊文字。历史图片、整份 PDF 和本地文件路径不会作为上下文发送。可以停止生成或失败后重试。
- **保存范围**：主对话与旁聊各有草稿、选区和历史，共用服务设置。对话、草稿、选区和凭据都不写入笔记文件。退出编辑器前请另存需要保留的回答。桌面端协议和登录方式见下文。

## 字体与许可

四端随应用离线分发 [GNOME Adwaita Fonts 51.0](https://download.gnome.org/sources/adwaita-fonts/51/) 中未经修改的可变字体 `AdwaitaSans-Regular.ttf`。界面的拉丁字母和数字默认使用 **Adwaita Sans**；中文等缺少的字形由系统字体回退。PDF 原文、KaTeX 数学字体和系统图标各自保留原有字体。

字体使用 [SIL Open Font License 1.1](https://github.com/GNOME/adwaita-fonts/blob/51.0/LICENSE)，允许与软件一起打包、嵌入和再分发，须保留版权与许可，不得单独出售字体。每个安装包都附带上游完整声明：[桌面](./public/fonts/Adwaita-OFL.txt) · [Android](./android/app/src/main/assets/fonts/Adwaita-OFL.txt) · [iPadOS](./ios/MathNote/Fonts/Adwaita-OFL.txt) · [HarmonyOS](./harmony/entry/src/main/resources/rawfile/fonts/Adwaita-OFL.txt)。`npm run test:workspace` 校验各份文件的 SHA-256。

## 桌面端功能

**手写**

- 压感笔 / 固定线宽圆珠笔 / 强压感钢笔，Catmull-Rom 重采样 + 变宽轮廓渲染
- 固定宽度、平口矩形荧光笔，单击显示竖直笔尖而非圆点
- `pointerrawupdate` + `getCoalescedEvents()`，不丢中间采样点
- 实时落笔增量渲染，抬笔整笔高质量重绘
- 笔刷 / 荧光笔 / 笔画橡皮 / 矩形框选 / 自由套索
- 每种笔型独立记忆颜色与粗细，再次点击当前工具弹出设置浮层；橡皮可调半径
- 数位笔橡皮端自动临时擦除，笔杆侧键可在橡皮浮层里开关
- 数位板 / 数位屏（Wacom、Ugee 等通过 Pointer Events 上报压感的设备）：支持压感、橡皮端与侧键；橡皮浮层可开启「仅数位笔书写（忽略鼠标 / 手指）」掌拒模式并会持久化
- 撤销、重做、清空、适应宽度缩放
- `Ctrl/⌘ + 滚轮`以鼠标位置为锚点缩放
- 自绘标题栏 + Window Controls Overlay：窗口按钮交给桌面环境，圆角由客户端装饰负责
- 设置里可关闭过渡动画

**PDF 作业**

- 支持单份最多 200 MB、2000 页的 PDF。滚动时复用页面预览，停下后按显示倍率重绘可见区域。随包提供 PDF.js 字符映射、标准字体、图像解码和色彩配置资源。
- 页面缩略图缓存，写笔迹时不重复渲染 PDF
- 空白页和 PDF 页可混在同一份笔记里

**选区 → AI**

- 矩形框选或自由套索，选中即自动附加到 AI 输入框
- 按缩放和屏幕密度重绘选区，最长边限制在 1760 像素；PDF 题干和手写笔迹一起合成
- 套索按多边形裁剪，不会把框外的印刷内容带进去

**AI 面板**

- Markdown + KaTeX 渲染，流式输出，可停止、复制原文
- 自动兼容模型混用的 `\(...\)` / `\[...\]` / `$...$` / `$$...$$` 定界符，并展开成正确的 display block
- 主对话和旁聊各自流式输出，支持提示词预设、选区预览、原题定位与引用追问
- OpenAI 兼容协议（DeepSeek / Kimi / 本地 vLLM / Ollama 等）+ Anthropic + Codex Responses（ChatGPT 订阅）
- API 请求由主进程发出，密钥通过系统安全存储加密；系统无法安全保存时，仅在当前运行中使用

**笔记库**

- 启动进入笔记库，可新建或打开最近编辑的 `.mnote`
- 新建时选择竖版 / 横版 / 无边画布
- 支持按名称搜索、星标、排序及画廊 / 列表切换。最近记录默认保留 12 条，星标文件额外保留，移除记录不删除本地文件。
- 返回笔记库时若有未保存修改，会提示保存 / 不保存 / 取消

**页面与画布**

- 在相邻页都可见时，落笔所在页决定修改对象。滚到别处再撤销，会定位到编辑过的页面。
- 仅挂载视口附近的纸张和绘图层，切换书写页时保留已绘制的 PDF 背景。
- 无边模式使用视口相机：滚轮平移、Ctrl+滚轮以光标为中心缩放，笔迹坐标不设边界

**外观与笔刷**

- 主题色可自定义，应用到按钮、选中态、链接和 AI 面板强调色，并持久化
- 从顶部选笔，再点同一支笔可调整参数。清空笔迹在「更多」中。纸张样式随笔记保存，桌面还提供点阵纸。
- 页面栏和 AI 面板默认收起。点文档标题打开文件菜单；框选或套索选中笔迹会打开 AI 面板。
- 每支笔独立记忆颜色、粗细和三点压感曲线
- 压感曲线可在笔刷浮层里拖拽控制点，曲线随笔画保存，旧笔记仍按原 gamma 渲染

**文档**

- `.mnote` = zip（`doc.json` + 原始 PDF），笔迹是矢量数据，不是位图
- 文档记录纸张方向和当前页
- 新建 / 打开 / 保存 / 另存为，未保存标记，关窗口前原生确认

## 运行

桌面开发需要 Node.js 和 npm。从仓库根目录运行：

```bash
npm ci
# Electron 二进制如果因为网络 / npm 安装策略没装上：
node node_modules/electron/install.js

npm run dev        # Vite + Electron 开发模式
npm run typecheck
npm run build
npm start          # 生产模式（需先 build）
npm run test:ai    # 本地 mock SSE，验证 OpenAI / Anthropic / Codex 协议
npm run test:codex # 验证 Codex 登录状态、令牌刷新写回、OAuth 回调
npm run test:latex # 验证公式定界符归一化
npm run test:ink   # 验证笔刷压感与荧光笔形状
npm run test:workspace    # 连续页面、缩放、分栏、问答上下文、字体和许可
npm run test:android-core # 共享 C++ 笔迹内核与 TypeScript 几何对照
npm run test:ios          # macOS + Xcode：Objective-C++ 桥和 Swift 模型
npm run test:harmony-core # C++ / NAPI 桥
npm run test:harmony      # 在主机上运行 ArkTS 几何、历史和存储模型测试
```

macOS 标题栏使用自绘内容 + 系统红绿灯按钮（`hidden` + `trafficLightPosition`），
快捷键同时接受 `Ctrl` 和 `⌘`。可用 [`test-assets/sample-homework.pdf`](./test-assets/sample-homework.pdf) 试读两页作业。笔具图和着色遮罩可用 `npm run render:tools` 重新生成。应用图标与标志可用 `npm run render:icons` 从同一份笔迹几何重新生成（含 iOS `AppIcon.icon` Liquid Glass 分层、macOS `.icns`、Android 自适应与单色图标、HarmonyOS 分层图标）。

### 打包 macOS 应用

```bash
npm run package:mac
# 产物：release/MathNote-0.1.0-mac-arm64.dmg 和 release/MathNote-0.1.0-mac-arm64.zip
```

没有 Apple Developer ID 时，`scripts/after-pack.cjs` 会对 `.app` 做本地 ad-hoc 签名。公开分发应配置 Developer ID 签名和公证。

## 快捷键

`Ctrl` 在 macOS 上也接受 `⌘`。

| 键 | 动作 |
|---|---|
| `P` / `B` / `F` | 压感笔 / 圆珠笔 / 钢笔 |
| `H` / `E` | 荧光笔 / 橡皮 |
| `S` / `L` | 矩形框选 / 套索 |
| `Ctrl+Z` / `Ctrl+Shift+Z` | 撤销 / 重做 |
| `滚轮` / `Shift+滚轮` | 上下连续滚动 / 左右平移纸张 |
| `Ctrl+滚轮` | 以鼠标位置为中心缩放 |
| `Ctrl` + `＋` / `−` / `0` | 放大 / 缩小 / 适宽 |
| `Alt+1` / `Alt+2` / `Alt+3` | 定位笔记 / 主对话 / 旁聊（macOS 用 `Option`） |
| `Ctrl+N` / `Ctrl+O` / `Ctrl+S` | 新建 / 打开 / 保存 |
| `Ctrl+G` | 跳转到指定页（也可点击底部页码或「更多 → 跳转到页码」） |
| `Ctrl+Shift+S` | 另存为 |

## 桌面 AI 配置

笔记库右上角齿轮或编辑器「更多 → 设置」中选供应商，确认 Base URL 和模型，再填 API Key。更改接口地址时需重新输入密钥。

- **Codex（ChatGPT 订阅登录）**：不需要 API Key，直接复用 Codex 的 ChatGPT 订阅登录。读取 `~/.codex/auth.json`（或 `$CODEX_HOME/auth.json`），和 `codex` CLI / pi / OpenCode 共用同一份登录与订阅额度；`codex login` 已登录的话选中即可用。
  - 设置里会显示账号邮箱、套餐与令牌有效期；没有登录时可点「登录 Codex」，会打开浏览器完成 ChatGPT OAuth（PKCE + `http://localhost:1455/auth/callback`），写回同一份 `auth.json`。浏览器没自动跳回时可把完整回调地址粘贴到设置里手动提交。
  - 令牌过期会在发请求前自动刷新；遇到 401 会强制刷新并重试一次；刷新后的 `access_token` / `refresh_token` / `id_token` 原子写回 `auth.json`，保留其它字段。
  - 走 Codex 后端的 Responses 协议（`https://chatgpt.com/backend-api/codex/responses`，SSE 流式），支持 `input_image` 图片输入。默认模型 `gpt-6.3-astra`，内置列表与 pi 一致的 Codex 可用模型。
- 预设覆盖 Codex、OpenAI、Anthropic、DeepSeek（默认）、OpenCode Go、Kimi、智谱 GLM、通义千问、硅基流动、火山方舟、百度千帆、腾讯混元、MiniMax、阶跃星辰、零一万物、魔搭、OpenRouter、Gemini、xAI、Mistral、Groq、Together、Ollama、LM Studio、自定义。
- **必须使用支持图片输入的多模态模型**，否则看不懂手写截图；设置里会标出每个预设的视觉能力。
- DeepSeek 官方 API 的图片支持随版本变化，发截图报错时改用 Codex / OpenCode Go / OpenRouter / 硅基流动里的 VL 模型。
- OpenCode Go 使用 `https://opencode.ai/inference/go/openai/v1`，应用会自动附带 `x-opencode-session` 会话头与 MathNote 的 User-Agent。
- Ollama 等本地服务可以留空 API Key。

## 打包 pacman

```bash
npm run package:pacman
# 产物：packaging/mathnote-0.1.0-1-x86_64.pkg.tar.zst
sudo pacman -U packaging/mathnote-0.1.0-1-x86_64.pkg.tar.zst
```

包依赖系统的 `electron44`，复用系统 Chromium。
需要 `makepkg`、`fakeroot` 和 `rsvg-convert` 或 ImageMagick 来构建图标。

## 目录

```
android/         原生 Android：Material 3、MotionEvent 压感、C++ 共享笔迹内核（android/core）
ios/             原生 iOS / iPadOS：SwiftUI + UIKit 画布、Apple Pencil、复用 android/core
harmony/         原生 HarmonyOS NEXT：ArkTS + ArkUI + NAPI、复用 android/core
electron/        主进程：窗口、文件、设置、AI 流式请求、Codex 登录（codex-auth.cjs）
packaging/       PKGBUILD、桌面入口、图标、pacman 打包
scripts/         dev 启动器、AI 协议测试、pacman 打包脚本
src/
  ink/           手写引擎：指针事件、压感、轮廓渲染、选区
  ui/            React 界面：标题栏、工具条、页面栏、AI 面板
  providers.ts   供应商预设
  pdf.ts         pdf.js 加载与区域渲染
  pageRender.ts  PDF 背景 + 笔迹的统一合成
  document.ts    .mnote 打包/解包
  App.tsx        文档、页面、选区、快捷键接线
```

## 已知限制 / 下一步

- 原生应用使用各自的本地 JSON 和 PDF 副本，尚未接入 `.mnote` 跨端互通、云同步或带批注的 PDF 导出。
- 使用混合尺寸的 500 页 PDF 在三种平板模拟器和 macOS 应用中验证了连续滚动、相邻页书写和跨页撤销。模拟器或注入事件无法验证真笔延迟、压感、掌拒和硬件快捷手势。
- AI 流程用本地模拟服务核对了请求内容、选区、引用与取消。实际图像识别和解题质量取决于所选模型，仍需用真实账号和题目验证。

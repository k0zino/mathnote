# MathNote for HarmonyOS

面向 MatePad 的原生 Stage 应用，使用 ArkTS、ArkUI、PDF Kit 和共享 C++17 笔迹内核。应用标识 `cn.mathnote.harmony`，入口 `EntryAbility`。通用操作见[从阅读到追问](../README.md#从阅读到追问)。

## 在 MatePad 上使用

1. 在笔记库点「导入 PDF」，选择 1–2000 页、最多 200 MB 的文件，或新建空白笔记。可搜索、改名和删除笔记。
2. 平板首次使用默认「仅手写笔」。单指上下滚动，双指可同时移动与缩放。要用手指写字，点顶栏手写笔开关或「更多 → 允许手指书写」。手机初始允许手指书写；已保存的设置优先。
3. 每页都可直接书写、擦除、圈题。停在页缝时无需先点一下激活页面。只有在最后一页底部继续上拉至提示出现后松手才会新增空白页。左上角缩略图或「更多 → 跳转到页码」可用于跳页。
4. 顶部选笔、粗细和颜色，再点当前工具可展开细调。白纸、白色方格、淡黄方格只作用于空白页。「纸张与缩放」可放大至 800%，也可恢复适宽或整页。
5. 点「圈选提问」后，手指或笔都可圈出题干和手写批注，沿对角线直拖可以框选。确认选区再发送。点回答上的页码可以回到原题，点「在旁聊追问」引用这一轮问答。
6. 拖动笔记和对话间的竖向分隔条可扩大左侧 PDF，最宽可占满窗口。双击分隔条恢复默认宽度。轻点或拖动顶栏短滑杆可平移视角。宽度至少 920 vp 时「更多」中提供三栏同屏。滑杆松手在栏边附近自动吸附（笔记齐左、双栏右缘齐右、旁聊齐右、窄分屏下主对话左缘齐左），自由停在中间则不吸附，转屏后吸附边仍贴齐。三栏带 16 vp 圆角和 1 vp 描边，栏间距与四边留白统一为 12 vp。桌面与启动图标使用 HarmonyOS 分层图标（1024×1024 纯色背景与透明前景）。

## 实现

源代码位于 [`entry/src/main/ets/`](./entry/src/main/ets/)。

| 位置 | 职责 |
|---|---|
| `entryability/EntryAbility.ets` | 加载页面，注册随包的 Adwaita Sans 并设置应用字体，缺字由系统回退 |
| `pages/Index.ets`、`components/LibraryView.ets` | 笔记库、文件选择、编辑器导航 |
| `components/EditorView.ets`、`components/PanoramaBar.ets`、`model/Panorama.ets` | 顶部工具、视角滑杆、分隔条、主对话和旁聊位置 |
| `components/InkCanvas.ets`、`ink/InkGeometry.ets` | 输入状态、连续页面几何、缩放、越界阻尼、笔迹命中 |
| `ink/Stylus.ets`、`ink/PenShortcuts.ets` | 工具分类、历史压力采样、可选 Pen Kit 手势 |
| `model/PdfPaper.ets`、`ink/QuestionSelection.ets` | PDF Kit 工作线程、可见页渲染、局部放大、选区遮罩与来源 |
| `model/NotebookController.ets`、`model/NotebookStore.ets` | 笔记、页面、撤销重做、自动保存、输入偏好 |
| `components/StudyPanel.ets`、`model/StudyAssistant.ets`、`model/StudyService.ets` | 两个会话、凭据、网络、预览、重试和取消 |

### 页面与笔迹

- 空白页大小为 820 × 1160 文档单位。按各页尺寸累计高度，二分查找当前页，间隔固定为 12 vp。双指中心落在页缝时也保留锚点，避免缩放长文档时累积位移。
- `taskpool` 中的任务持有各自的 PDF Kit 文档，返回页面比例或一个 `PixelMap`，结束时释放页面和文档。移动时使用附近页面的预览，停稳后用 `getAreaPixelMap()` 对可见范围补绘，单张细节图限制在约 480 万像素。
- 下层 Canvas 绘制纸面、PDF 和已提交笔迹，上层绘制实时笔画、橡皮和套索。已提交笔迹共享不可变数据，几何命令按页缓存。笔划和橡皮手势以落笔所在页为准，取消时恢复原状。
- [`ink_napi.cpp`](./entry/src/main/cpp/ink_napi.cpp) 把 `renderStroke(points, brush, size)` 交给 [`android/core/ink_core.cpp`](../android/core/ink_core.cpp)。输入为扁平的 `[x, y, pressure, tMs, ...]`，输出每五个数字描述一个绘图命令。仓库中的相对目录结构需保持不变。

### 手写笔

- `TouchEvent.sourceTool` 区分手指和手写笔。先消费 `getHistoricalPoints()` 中与当前触点匹配的历史位置、`force` 及时间，再加入最新采样。手指压力固定为 0.5。活动笔优先，`TouchType.Cancel` 会放弃未完成的修改。
- 工具包含压感笔、圆珠笔、钢笔、平口荧光笔和整笔橡皮。同一次擦除可一步撤销。颜色和粗细按工具保存。
- API 19 及以上且设备提供 `SystemCapability.Stylus.StylusService` 时，编辑器动态加载 Pen Kit，监听 `doubleTap` 和 `squeeze` 切换上次画笔与橡皮。退出时注销监听。具体事件取决于手写笔型号、系统和设置。
- 参考华为文档：[触摸事件](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ts-universal-events-touch) · [触屏输入指南](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/arkts-interaction-development-guide-touch-screen)。

### 存储和 AI

- `filesDir/mathnote_library.json` 保存笔记、纸张、当前页 ID、每页尺寸、原始页索引和笔迹。PDF 副本位于 `filesDir/<笔记 ID>.pdf`。删除单页后仍可撤销，删除整本笔记才清理 PDF 副本。滚动停稳后记录页码。每本笔记在内存保留最多 50 步撤销历史。
- 在 AI 栏选择 OpenAI、通义千问、智谱，或填写兼容 Chat Completions 的 HTTPS 地址和图片模型。接口和密钥一起存入系统 Asset Store，解锁后可读；留空密钥保存即可移除。Remote Communication Kit 请求禁用自动重定向。
- 选区与草稿由两个会话独立持有。仅在发送时提交当前附件和有限文字上下文，详见[AI 设置与隐私](../README.md#ai-设置与隐私)。字体版权与 OFL 随 HAP 分发，见 [`Adwaita-OFL.txt`](./entry/src/main/resources/rawfile/fonts/Adwaita-OFL.txt)。

## 构建与运行

本轮使用 HarmonyOS Command Line Tools **6.1.1.280** 和 HarmonyOS **6.1.1 (API 24)** SDK。`compileSdkVersion`、`targetSdkVersion` 为 `6.1.1(24)`；`compatibleSdkVersion` 为 `5.0.0(12)`。最低版本是工程声明，本轮运行验证使用 API 24。

用安装了相应 SDK 的 DevEco Studio 打开 `harmony/`，同步 hvigor 后运行 `entry`。真机部署请在 **Project Structure → Signing Configs** 配置签名。仓库不包含证书、私钥或签名配置。

命令行示例，从仓库根目录执行，按本机位置设置 `DEVECO`：

```bash
export DEVECO=/Volumes/data/toolchains/harmony/6.1.1.280/command-line-tools
export DEVECO_SDK_HOME="$DEVECO/sdk"
export PATH="$DEVECO/tool/node/bin:$DEVECO/bin:$DEVECO/sdk/default/openharmony/toolchains:$PATH"
cd harmony
ohpm install
hvigorw --mode module -p product=default -p module=entry@default \
  -p buildMode=debug assembleHap --no-daemon
```

默认产物 `entry/build/default/outputs/default/entry-default-unsigned.hap`。本轮 MatePad 模拟器允许安装未签名调试包。真机需要签名后的 HAP。API 12 的 JPEG 编码兼容分支仍会触发 `packing` 弃用警告，API 13 及以上使用 `packToData`。

```bash
hdc list targets
device="替换为设备标识"
hap="替换为可用于该设备的 HAP 路径"
hdc -t "$device" install -r "$hap"
hdc -t "$device" shell aa start -b cn.mathnote.harmony -a EntryAbility
```

## 验证范围

从仓库根目录运行 `npm ci` 后：

```bash
npm run test:harmony-core
npm run test:harmony
```

- 主机测试在模拟 NAPI 环境中运行实际 C++ 桥和共享内核，另用 ArkTS 源码测试分栏、2000 页几何、缩放、末页阻尼、取消、选区、持久化和跨页历史。
- 在 MatePad Pro 11 英寸、2560 × 1600 模拟器上验证了横竖屏、窄布局、全新安装默认手势、101 笔笔记、500 页混合比例 PDF、800% 局部渲染、页缝编辑、跨页撤销、上拉增页、AI 选区与旁聊。长文档和网络联调使用独立测试应用与本地模拟服务。
- 自由套索遮罩使用合成路径检查。真实 M-Pencil 曲线、压感、掌拒、快捷手势、输入法启用后的自定义输入及真实模型解题效果仍需实测。

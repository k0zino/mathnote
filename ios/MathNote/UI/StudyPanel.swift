import SwiftUI

struct StudyPanel: View {
    @ObservedObject var assistant: StudyAssistant
    @ObservedObject var account: StudyAccount
    let side: Bool
    let visible: Bool
    let canBranch: Bool
    let latest: StudyTurn?
    let branch: (StudyTurn) -> Void
    let locate: (StudyTurn) -> Void
    let select: () -> Void
    let reveal: (QuestionSource) -> Void
    let clear: () -> Void
    let close: () -> Void
    let bringForward: () -> Void
    @FocusState private var typing: Bool
    @State private var showPreview = false
    @State private var confirmClear = false

    private var waiting: Bool { assistant.pending != nil }
    private var empty: Bool { assistant.turns.isEmpty && !waiting }

    var body: some View {
        GeometryReader { geometry in
            if assistant.showSettings {
                StudySettings(assistant: assistant, account: account, config: account.service)
            } else if showPreview, let clip = assistant.clip {
                StudyPreview(clip: clip) { showPreview = false }
            } else {
                conversation(compact: geometry.size.height < 440)
            }
        }
        .background(Theme.surface)
        .onChange(of: visible) {
            if !visible { typing = false; confirmClear = false }
        }
        .onChange(of: assistant.reference?.id) { showPreview = false; confirmClear = false }
        .onChange(of: assistant.locate) { showPreview = false; confirmClear = false }
        .onChange(of: assistant.clip?.image) { showPreview = false; confirmClear = false }
    }

    private func conversation(compact: Bool) -> some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        if empty {
                            introduction
                        }
                        ForEach(assistant.turns) { turn in
                            VStack(alignment: .leading, spacing: 12) {
                                question(turn.question, source: turn.source)
                                Text(turn.answer)
                                    .lineSpacing(5)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contextMenu {
                                        Button("复制回答", systemImage: "doc.on.doc") { UIPasteboard.general.string = turn.answer }
                                    }
                                if !side {
                                    Button("在旁聊追问", systemImage: "arrow.turn.down.right") { branch(turn) }
                                        .font(.adwaita(.subheadline).weight(.medium)).disabled(!canBranch)
                                }
                            }
                            .id(turn.id)
                        }
                        if let pending = assistant.pending {
                            question(pending, source: assistant.clip?.source)
                            HStack { ProgressView(); Text("正在思考…").foregroundStyle(.secondary) }
                                .id("waiting")
                        }
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: assistant.turns.count) {
                    if let id = assistant.turns.last?.id { proxy.scrollTo(id, anchor: .top) }
                }
                .onChange(of: assistant.locate, initial: true) {
                    if let id = assistant.locate {
                        proxy.scrollTo(id, anchor: .top)
                        assistant.locate = nil
                    }
                }
                .onChange(of: waiting) { if waiting { proxy.scrollTo("waiting", anchor: .bottom) } }
            }
            if let error = assistant.error {
                HStack {
                    Text(error).font(.adwaita(.footnote)).foregroundStyle(.red)
                    Spacer()
                    Button("重试") { assistant.send(using: account.service) }.fixedSize()
                }.padding(.horizontal).padding(.vertical, 8)
            }
            composer(compact: compact)
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            if confirmClear {
                Text(side ? "清空旁聊？" : "清空主对话？").font(.adwaita(.subheadline).weight(.medium))
                Spacer()
                Button("取消") { confirmClear = false }
                Button("清空", role: .destructive) { clear(); confirmClear = false }.padding(.horizontal, 12)
            } else {
                Label(side ? "旁聊" : "主对话", systemImage: side ? "arrow.turn.down.right" : "sparkles")
                    .font(.adwaita(.headline)).lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    Button(side ? "旁聊 AI 设置" : "AI 设置", systemImage: "slider.horizontal.3") { openSettings() }.disabled(waiting)
                    Button(side ? "清空旁聊" : "清空主对话", systemImage: "trash") { bringForward(); confirmClear = true }
                        .disabled(assistant.turns.isEmpty && assistant.clip == nil && assistant.draft.isEmpty && assistant.reference == nil)
                    Button(side ? "收起旁聊" : "关闭助手", systemImage: "xmark", action: close)
                }.labelStyle(.iconOnly).buttonStyle(StudyIconStyle()).tint(.primary)
            }
        }
        .padding(.leading, 16).padding(.trailing, 4).frame(minHeight: 48)
    }

    private func openSettings() {
        bringForward()
        assistant.showSettings = true
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 14) {
            if assistant.reference != nil {
                Text("想追问哪一步？").font(.adwaita(.title3).bold())
                suggestion("这一步为什么成立？", symbol: "questionmark.circle")
                suggestion("换一种方法讲解", symbol: "arrow.triangle.2.circlepath")
                suggestion("举一个类似的例子", symbol: "lightbulb")
            } else if assistant.clip == nil {
                Text(side ? "单独聊一个问题" : "从一道题开始").font(.adwaita(.title3).bold())
                Text(side ? "从主对话引用一条回答，或在这里另起话题。旁聊内容只留在这里。"
                     : "在 PDF 或手写笔记上圈出题目，也可以直接输入问题。")
                    .font(.adwaita(.subheadline)).foregroundStyle(.secondary)
                if side, let latest {
                    Button("引用主对话最新回答", systemImage: "arrow.turn.down.right") { branch(latest) }
                }
                Button("圈选提问", systemImage: "lasso", action: select)
                    .buttonStyle(.bordered)
            } else {
                Text("想先弄懂哪一步？").font(.adwaita(.title3).bold())
                suggestion("分步讲解这道题", symbol: "list.number")
                suggestion("只给提示，先不说答案", symbol: "lightbulb")
                suggestion("检查我的推导，指出第一处错误", symbol: "checkmark.circle")
            }
            if account.service.key.isEmpty {
                Button("设置图像模型", systemImage: "key") { openSettings() }
                    .font(.adwaita(.subheadline))
            }
        }
        .padding(.top, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func suggestion(_ text: String, symbol: String) -> some View {
        Button { assistant.draft = text } label: {
            Label(text, systemImage: symbol)
                .font(.adwaita(.subheadline)).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        }
    }

    private func question(_ text: String, source: QuestionSource?) -> some View {
        VStack(alignment: .trailing, spacing: 5) {
            if let source {
                Button {
                    typing = false
                    reveal(source)
                } label: {
                    HStack(spacing: 4) {
                        Text(source.label)
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.adwaita(.footnote).weight(.medium))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("回到题目，\(source.label)")
            }
            Text(text).textSelection(.enabled)
                .padding(.horizontal, 13).padding(.vertical, 10)
                .background(.tint.opacity(0.12), in: .rect(cornerRadius: 16))
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var disclosure: String {
        if assistant.reference != nil {
            return assistant.clip == nil ? "发送引用和最近 2 轮旁聊" : "发送引用、此选区和最近 2 轮旁聊"
        }
        return assistant.clip == nil ? "发送问题与最近 3 轮对话" : "发送此选区和最近 3 轮对话 · 不上传整份 PDF"
    }

    private func composer(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reference = assistant.reference {
                HStack {
                    Button { locate(reference) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("引用主对话 · 查看原回答").font(.adwaita(.caption).weight(.medium))
                            Text(reference.answer).lineLimit(compact ? 1 : 2).font(.adwaita(.caption)).foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityLabel("查看原回答")
                    Button("移除引用", systemImage: "xmark.circle.fill") { assistant.reference = nil }
                        .labelStyle(.iconOnly).buttonStyle(StudyIconStyle()).tint(.secondary).disabled(waiting)
                }
            }
            if let clip = assistant.clip {
                HStack(spacing: 10) {
                    Button { bringForward(); showPreview = true } label: {
                        Image(uiImage: clip.image).resizable().scaledToFit()
                            .frame(width: compact ? 64 : 92, height: compact ? 42 : 64)
                            .background(.white).clipShape(.rect(cornerRadius: 6))
                    }.accessibilityLabel(side ? "预览旁聊选区" : "预览选区")
                    Button { typing = false; reveal(clip.source) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(clip.label).font(.adwaita(.subheadline).weight(.medium))
                            Text("定位原页").font(.adwaita(.caption)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Button(side ? "移除旁聊选区" : "移除选区", systemImage: "xmark.circle.fill") { assistant.clip = nil }
                        .labelStyle(.iconOnly).buttonStyle(StudyIconStyle()).tint(.secondary).disabled(waiting)
                }
            }
            VStack(spacing: 6) {
                TextField(side ? "输入旁聊问题…" : assistant.clip != nil ? "这道题怎么做？" : "输入问题或追问…",
                          text: $assistant.draft, axis: .vertical)
                    .lineLimit(1...(compact ? 1 : 5)).focused($typing).disabled(waiting)
                    .accessibilityLabel(side ? "输入旁聊问题" : "输入问题")
                    .onChange(of: typing) { if typing { bringForward() } }
                    .padding(.horizontal, 12).padding(.top, 12)
                HStack {
                    Button(side ? "为旁聊圈选" : "重新圈选", systemImage: "lasso", action: select).disabled(waiting)
                    Text(account.service.model).font(.adwaita(.caption)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    if waiting {
                        Button(side ? "停止旁聊" : "停止生成", systemImage: "stop.circle.fill") { assistant.stop() }.font(.title)
                    } else {
                        Button(side ? "发送旁聊" : "发送", systemImage: "arrow.up.circle.fill") {
                            typing = false
                            assistant.send(using: account.service)
                        }
                        .font(.title)
                        .disabled(assistant.clip == nil && assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .labelStyle(.iconOnly).buttonStyle(StudyIconStyle())
            }
            .background(Theme.surface2, in: .rect(cornerRadius: 17))
            .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(.quaternary) }
            Text(disclosure)
                .font(.adwaita(.caption2)).foregroundStyle(.secondary)
        }.padding(12)
    }
}

private struct StudyPreview: View {
    let clip: QuestionClip
    let done: () -> Void
    @State private var zoom = 1.0
    @GestureState private var scale = 1.0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(clip.label).font(.adwaita(.headline))
                Spacer()
                Button("完成", action: done)
            }.padding(.horizontal).frame(height: 48)
            GeometryReader { geometry in
                let magnification = min(5, max(1, zoom * scale))
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: clip.image).resizable().scaledToFit()
                        .frame(width: geometry.size.width * magnification, height: geometry.size.height * magnification)
                }
                .simultaneousGesture(MagnifyGesture()
                    .updating($scale) { value, scale, _ in scale = value.magnification }
                    .onEnded { value in zoom = min(5, max(1, zoom * value.magnification)) })
                .onTapGesture(count: 2) { zoom = zoom == 1 ? 2 : 1 }
            }
        }
    }
}

private struct StudyIconStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle()).foregroundStyle(.tint)
            .opacity(isEnabled ? (configuration.isPressed ? 0.45 : 1) : 0.3)
    }
}

private struct StudySettings: View {
    @ObservedObject var assistant: StudyAssistant
    @ObservedObject var account: StudyAccount
    @State var config: StudyService
    @State private var error: String?
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("取消") { assistant.showSettings = false }
                Spacer()
                Text("AI 设置").font(.adwaita(.headline))
                Spacer()
                Button("保存") {
                    do {
                        config.base = config.base.trimmingCharacters(in: .whitespacesAndNewlines)
                        config.model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
                        config.key = config.key.trimmingCharacters(in: .whitespacesAndNewlines)
                        try config.save()
                        account.service = config
                        assistant.error = nil
                        assistant.showSettings = false
                    } catch { self.error = error.localizedDescription }
                }.fontWeight(.semibold)
            }.padding(.horizontal).frame(height: 48)
            Form {
                Section {
                    Menu("使用预设") {
                        ForEach(StudyService.presets, id: \.1) { preset in
                            Button(preset.0) { config.base = preset.1; config.model = preset.2 }
                        }
                    }
                    TextField("接口地址（含版本路径）", text: $config.base)
                        .keyboardType(.URL).accessibilityLabel("接口地址")
                        .onChange(of: config.base) { config.key = "" }
                    TextField("模型名称", text: $config.model).accessibilityLabel("模型名称")
                    SecureField("API Key", text: $config.key).privacySensitive()
                } header: {
                    Text("图像模型")
                } footer: {
                    Text("支持 OpenAI 兼容的 Chat Completions 接口。选用支持图片的模型。密钥保存在此设备的钥匙串中，留空保存可移除。更改接口后需重新输入。")
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
        }
    }
}

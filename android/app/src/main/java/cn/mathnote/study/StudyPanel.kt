package cn.mathnote.study

import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.activity.compose.BackHandler
import cn.mathnote.R
import cn.mathnote.ToolButton
import cn.mathnote.ink.QuestionSource
import kotlinx.coroutines.launch

@Composable
internal fun StudyPanel(
    assistant: StudyAssistant, side: Boolean, canBranch: Boolean, latest: StudyTurn?,
    branch: (StudyTurn) -> Unit, locate: (StudyTurn) -> Unit,
    select: () -> Unit, reveal: (QuestionSource) -> Unit, clear: () -> Unit, close: () -> Unit, onFocus: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val focus = LocalFocusManager.current
    val list = rememberLazyListState()
    val clip = assistant.clip
    val pending = assistant.pending
    val reference = assistant.reference
    var preview by remember(clip) { mutableStateOf(false) }
    var confirmClear by remember { mutableStateOf(false) }
    val turns = assistant.turns
    val target = assistant.locate
    LaunchedEffect(reference, clip) {
        preview = false
        confirmClear = false
    }
    LaunchedEffect(target) {
        if (target != null) {
            preview = false
            confirmClear = false
            val index = turns.indexOfFirst { it === target }
            if (index >= 0) list.scrollToItem(index)
            assistant.locate = null
        }
    }
    LaunchedEffect(turns.size, pending) {
        if (pending != null) list.scrollToItem(turns.size)
        else if (turns.isNotEmpty()) list.scrollToItem(turns.lastIndex)
    }
    BackHandler(assistant.showSettings || preview || confirmClear) {
        assistant.showSettings = false
        preview = false
        confirmClear = false
    }
    Surface(Modifier.fillMaxSize(), color = colors.surface) {
        if (assistant.showSettings) {
            SettingsForm(assistant)
            return@Surface
        }
        if (preview && clip != null) {
            var zoom by remember { mutableFloatStateOf(1f) }
            var offset by remember { mutableStateOf(Offset.Zero) }
            Column {
                Row(Modifier.fillMaxWidth().padding(start = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(clip.label, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    TextButton(onClick = { preview = false }) { Text("完成") }
                }
                Image(clip.image.asImageBitmap(), "选区大图", Modifier.fillMaxSize().clipToBounds()
                    .pointerInput(clip) {
                        detectTransformGestures { _, pan, scale, _ ->
                            zoom = (zoom * scale).coerceIn(1f, 5f)
                            val dx = size.width * (zoom - 1) / 2
                            val dy = size.height * (zoom - 1) / 2
                            offset = Offset((offset.x + pan.x).coerceIn(-dx, dx), (offset.y + pan.y).coerceIn(-dy, dy))
                        }
                    }.graphicsLayer {
                        scaleX = zoom; scaleY = zoom; translationX = offset.x; translationY = offset.y
                    })
            }
            return@Surface
        }
        BoxWithConstraints(Modifier.fillMaxSize().imePadding()) {
        val compact = maxHeight < 440.dp
        Column(Modifier.fillMaxSize()) {
            Row(Modifier.fillMaxWidth().height(48.dp).padding(start = 14.dp, end = 4.dp),
                verticalAlignment = Alignment.CenterVertically) {
                if (confirmClear) {
                    Text(if (side) "清空旁聊？" else "清空主对话？", Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
                    TextButton(onClick = { confirmClear = false }) { Text("取消") }
                    TextButton(onClick = { clear(); confirmClear = false }) { Text("清空", color = colors.error) }
                } else {
                    if (side) Icon(painterResource(R.drawable.nav_branch), null, Modifier.size(21.dp), tint = colors.primary)
                    else Icon(painterResource(R.drawable.nav_ai), null, Modifier.size(22.dp), tint = colors.primary)
                    Text(if (side) "旁聊" else "主对话", Modifier.padding(start = 8.dp).weight(1f),
                        style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    ToolButton(R.drawable.nav_settings, if (side) "旁聊 AI 设置" else "AI 设置", assistant.ready && pending == null) {
                        onFocus()
                        assistant.showSettings = true
                    }
                    IconButton(enabled = turns.isNotEmpty() || assistant.draft.isNotEmpty() || clip != null || reference != null,
                        onClick = { onFocus(); confirmClear = true }) {
                        Icon(Icons.Default.Delete, if (side) "清空旁聊" else "清空主对话")
                    }
                    IconButton(onClick = close) { Icon(Icons.Default.Close, if (side) "收起旁聊" else "关闭助手") }
                }
            }
            HorizontalDivider()
            LazyColumn(Modifier.fillMaxWidth().weight(1f), state = list, contentPadding = PaddingValues(16.dp),
                verticalArrangement = Arrangement.spacedBy(18.dp)) {
                if (turns.isEmpty() && pending == null) item {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(when {
                            reference != null -> "想追问哪一步？"
                            clip != null -> "想先弄懂哪一步？"
                            side -> "单独聊一个问题"
                            else -> "从一道题开始"
                        },
                            style = MaterialTheme.typography.titleLarge)
                        if (reference != null) {
                            listOf("这一步为什么成立？", "换一种方法讲解", "举一个类似的例子").forEach { prompt ->
                                SuggestionChip(onClick = { assistant.draft = prompt }, label = { Text(prompt) })
                            }
                        } else if (clip == null) {
                            Text(if (side) "从主对话引用一条回答，或在这里另起话题。旁聊内容只留在这里。"
                                else "在 PDF 或手写笔记上圈出题目，也可以直接输入问题。",
                                color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
                            if (side && latest != null) {
                                TextButton(onClick = { branch(latest) }) { Text("引用主对话最新回答") }
                            }
                            FilledTonalButton(onClick = select) {
                                Icon(painterResource(R.drawable.nav_lasso), null, Modifier.size(19.dp))
                                Text("圈选提问", Modifier.padding(start = 6.dp))
                            }
                        } else {
                            listOf("分步讲解这道题", "只给提示，先不说答案", "检查我的推导，指出第一处错误").forEach { prompt ->
                                SuggestionChip(onClick = { assistant.draft = prompt }, label = { Text(prompt) })
                            }
                        }
                        if (assistant.ready && assistant.service.key.isEmpty()) TextButton(onClick = {
                            onFocus(); assistant.showSettings = true
                        }) {
                            Text("设置图像模型")
                        }
                    }
                }
                itemsIndexed(turns) { _, turn ->
                    Question(turn.question, turn.source, reveal)
                    SelectionContainer { Text(turn.answer, Modifier.padding(top = 12.dp)) }
                    if (!side) TextButton(enabled = canBranch, onClick = { branch(turn) }) {
                        Icon(painterResource(R.drawable.nav_branch), null, Modifier.size(17.dp))
                        Text("在旁聊追问", Modifier.padding(start = 6.dp))
                    }
                }
                if (pending != null) item {
                    Question(pending, clip?.source, reveal)
                    Row(Modifier.padding(top = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                        Text("正在思考…", Modifier.padding(start = 10.dp), color = colors.onSurfaceVariant)
                    }
                }
            }
            Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)) {
                assistant.error?.let { error ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(error, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = colors.error)
                        TextButton(onClick = assistant::send) { Text("重试") }
                    }
                }
                if (reference != null) {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f).clickable { locate(reference) }.padding(start = 4.dp)) {
                            Text("引用主对话 · 查看原回答", style = MaterialTheme.typography.labelMedium, color = colors.primary)
                            Text(reference.answer, maxLines = if (compact) 1 else 2, overflow = TextOverflow.Ellipsis,
                                style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
                        }
                        IconButton(enabled = pending == null, onClick = { assistant.reference = null }) {
                            Icon(Icons.Default.Close, "移除引用", Modifier.size(18.dp))
                        }
                    }
                }
                if (clip != null) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Image(clip.image.asImageBitmap(), if (side) "预览旁聊选区" else "预览选区", Modifier.size(if (compact) 62.dp else 92.dp,
                            if (compact) 42.dp else 64.dp).clip(RoundedCornerShape(8.dp)).background(Color.White)
                            .clickable { onFocus(); preview = true })
                        Column(Modifier.weight(1f).clickable { reveal(clip.source) }.padding(10.dp)) {
                            Text(clip.label, style = MaterialTheme.typography.labelLarge, color = colors.primary)
                            Text("定位原页", style = MaterialTheme.typography.labelSmall, color = colors.onSurfaceVariant)
                        }
                        IconButton(enabled = pending == null, onClick = { assistant.clip = null }) {
                            Icon(Icons.Default.Close, if (side) "移除旁聊选区" else "移除选区", Modifier.size(18.dp))
                        }
                    }
                }
                Surface(shape = RoundedCornerShape(22.dp), color = colors.surfaceContainer) {
                    Column {
                        TextField(assistant.draft, { assistant.draft = it }, Modifier.fillMaxWidth()
                            .onFocusChanged { if (it.isFocused) onFocus() }, maxLines = if (compact) 1 else 4,
                            enabled = pending == null, placeholder = {
                                Text(if (side) "输入旁聊问题…" else if (clip != null) "这道题怎么做？" else "输入问题或追问…")
                            }, colors = TextFieldDefaults.colors(
                                unfocusedContainerColor = Color.Transparent, focusedContainerColor = Color.Transparent,
                                unfocusedIndicatorColor = Color.Transparent, focusedIndicatorColor = Color.Transparent,
                                disabledIndicatorColor = Color.Transparent,
                            ))
                        Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp).padding(bottom = 4.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            ToolButton(R.drawable.nav_lasso, if (side) "为旁聊圈选" else "重新圈选", pending == null, action = select)
                            Text(assistant.service.model, Modifier.weight(1f), style = MaterialTheme.typography.labelSmall,
                                color = colors.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            if (pending != null) TextButton(onClick = assistant::stop) { Text("停止") }
                            else FilledIconButton(onClick = { focus.clearFocus(); assistant.send() },
                                enabled = assistant.ready && (clip != null || assistant.draft.isNotBlank())) {
                                Icon(Icons.AutoMirrored.Filled.Send, if (side) "发送旁聊" else "发送", Modifier.size(20.dp))
                            }
                        }
                    }
                }
                Text(when {
                    reference != null && clip != null -> "发送引用、此选区和最近 2 轮旁聊"
                    reference != null -> "发送引用和最近 2 轮旁聊"
                    clip != null -> "发送此选区和最近 3 轮对话 · 不上传整份 PDF"
                    else -> "发送问题与最近 3 轮对话"
                },
                    style = MaterialTheme.typography.labelSmall, color = colors.onSurfaceVariant)
            }
        }
        }
    }
}

@Composable
private fun Question(question: String, source: QuestionSource?, reveal: (QuestionSource) -> Unit) {
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.End) {
        if (source != null) TextButton(onClick = { reveal(source) }) {
            Text(source.label, style = MaterialTheme.typography.labelMedium)
            Spacer(Modifier.width(4.dp))
            Icon(Icons.AutoMirrored.Filled.ArrowForward, "回到题目", Modifier.size(14.dp).rotate(-45f))
        }
        Surface(shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.secondaryContainer) {
            SelectionContainer { Text(question, Modifier.padding(horizontal = 14.dp, vertical = 10.dp)) }
        }
    }
}

@Composable
private fun SettingsForm(assistant: StudyAssistant) {
    val scope = rememberCoroutineScope()
    var config by remember { mutableStateOf(assistant.service) }
    var presets by remember { mutableStateOf(false) }
    var saving by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val dismiss = { if (!saving) assistant.showSettings = false }
    Column(Modifier.fillMaxSize().padding(horizontal = 14.dp, vertical = 4.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("AI 设置", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            TextButton(onClick = dismiss, enabled = !saving) { Text("取消") }
            TextButton(enabled = !saving, onClick = {
                saving = true
                scope.launch {
                    try { assistant.configure(StudyService(config.base.trim(), config.model.trim(), config.key.trim())) }
                    catch (e: Exception) {
                        error = (e as? StudyError)?.message ?: "密钥保存失败，请解锁设备后重试"
                        saving = false
                    }
                }
            }) { Text("保存") }
        }
        Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Box {
                    TextButton(onClick = { presets = true }) {
                        Text("使用预设"); Icon(Icons.Default.ArrowDropDown, null)
                    }
                    DropdownMenu(presets, { presets = false }) {
                        StudyService.presets.forEach { (name, preset) ->
                            DropdownMenuItem(text = { Text(name) }, onClick = {
                                config = preset.copy(key = if (config.base == preset.base) config.key else "")
                                presets = false
                            })
                        }
                    }
                }
                OutlinedTextField(config.base, { config = config.copy(base = it, key = "") },
                    Modifier.fillMaxWidth(), label = { Text("接口地址（含 /v1）") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri))
                OutlinedTextField(config.model, { config = config.copy(model = it) }, Modifier.fillMaxWidth(),
                    label = { Text("模型名称") }, singleLine = true)
                OutlinedTextField(config.key, { config = config.copy(key = it) }, Modifier.fillMaxWidth(),
                    label = { Text("API Key") }, singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
                Text("使用兼容 OpenAI Chat Completions 的图像模型。密钥由 Android Keystore 保护，留空保存可移除。更改接口后需重新输入。",
                    style = MaterialTheme.typography.bodySmall)
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        }
    }
}

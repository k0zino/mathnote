package cn.mathnote

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

@Composable
fun NotebookLibrary(
    notebooks: List<Notebook>,
    currentNotebookId: String,
    persistenceFailed: Boolean,
    onCreate: () -> Unit,
    onSelect: (String) -> Unit,
) {
    var query by rememberSaveable { mutableStateOf("") }
    val matches = notebooks.asReversed().filter { it.name.contains(query.trim(), ignoreCase = true) }
    val colors = MaterialTheme.colorScheme
    val tablet = LocalConfiguration.current.screenWidthDp >= 700
    Scaffold { padding ->
        Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.TopCenter) {
            LazyVerticalGrid(
                columns = GridCells.Adaptive(if (tablet) 206.dp else 300.dp),
                modifier = Modifier.widthIn(max = 1024.dp).fillMaxSize(),
                contentPadding = PaddingValues(18.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Image(painterResource(R.drawable.mathnote), null, Modifier.size(36.dp))
                        Text("MathNote", Modifier.weight(1f).padding(start = 10.dp),
                            style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                        Text("笔记库", color = colors.onSurfaceVariant, fontWeight = FontWeight.Medium)
                    }
                }
                item(span = { GridItemSpan(maxLineSpan) }) {
                    OutlinedTextField(
                        value = query, onValueChange = { query = it }, singleLine = true,
                        placeholder = { Text("搜索笔记") },
                        leadingIcon = { Icon(Icons.Default.Search, null) },
                        trailingIcon = {
                            if (query.isNotEmpty()) IconButton(onClick = { query = "" }) {
                                Icon(Icons.Default.Close, "清除搜索")
                            }
                        },
                        shape = RoundedCornerShape(16.dp),
                        colors = OutlinedTextFieldDefaults.colors(
                            unfocusedBorderColor = colors.outlineVariant,
                            unfocusedContainerColor = colors.surface,
                            focusedContainerColor = colors.surface,
                        ),
                    )
                }
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Surface(onClick = onCreate, shape = RoundedCornerShape(20.dp)) {
                        Box(Modifier.background(Brush.horizontalGradient(
                            listOf(Color(0xFFEBF2FF), Color(0xFFD6E5FF))
                        ))) {
                            Image(painterResource(R.drawable.notepaper), null,
                                Modifier.align(Alignment.BottomEnd).widthIn(max = 212.dp)
                                    .fillMaxWidth(.96f).aspectRatio(192f / 132))
                            Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Text("新建笔记", color = Color(0xFF18243C), fontWeight = FontWeight.Bold,
                                    style = MaterialTheme.typography.titleLarge)
                                Text("空白竖版 · A4", color = Color(0xFF52617A))
                                Icon(Icons.Default.Add, null, Modifier.size(34.dp)
                                    .background(Color.White, CircleShape).padding(6.dp), tint = Color(0xFF3B64DC))
                            }
                        }
                    }
                }
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Column {
                        if (persistenceFailed) Text("保存失败，请检查设备存储空间", color = colors.error)
                        Text((if (query.isBlank()) "我的笔记" else "搜索结果") + " · ${matches.size}",
                            Modifier.padding(top = 10.dp), style = MaterialTheme.typography.titleMedium)
                    }
                }
                if (matches.isEmpty()) item(span = { GridItemSpan(maxLineSpan) }) {
                    Column(Modifier.padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text("没有匹配的笔记", color = colors.onSurfaceVariant)
                        TextButton(onClick = { query = "" }) { Text("清除搜索") }
                    }
                }
                items(matches, key = { it.id }) { notebook ->
                    Surface(onClick = { onSelect(notebook.id) }, shape = RoundedCornerShape(16.dp)) {
                        Column {
                            if (tablet) {
                                Box(Modifier.fillMaxWidth().background(colors.secondaryContainer).padding(14.dp),
                                    contentAlignment = Alignment.Center) {
                                    PagePreview(notebook.pages.first(), Modifier.width(112.dp))
                                }
                            }
                            Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                                if (!tablet) Icon(Icons.Default.Edit, null, Modifier.size(44.dp)
                                    .background(colors.secondaryContainer, RoundedCornerShape(12.dp))
                                    .padding(12.dp), tint = colors.primary)
                                Column(Modifier.weight(1f)) {
                                    Text(notebook.name, style = MaterialTheme.typography.titleMedium,
                                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text("${notebook.pages.size} 页", style = MaterialTheme.typography.bodySmall,
                                        color = colors.onSurfaceVariant)
                                }
                                if (notebook.id == currentNotebookId) {
                                    Text("上次编辑", color = colors.primary, style = MaterialTheme.typography.labelMedium)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

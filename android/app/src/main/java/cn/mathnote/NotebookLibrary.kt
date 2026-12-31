package cn.mathnote

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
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
    var alphabetical by rememberSaveable { mutableStateOf(false) }
    val matches = remember(notebooks, query, alphabetical, currentNotebookId) {
        val filtered = notebooks.asReversed().filter { it.name.contains(query.trim(), ignoreCase = true) }
        if (alphabetical) filtered.sortedBy { it.name.lowercase() }
        else filtered.sortedByDescending { it.id == currentNotebookId }
    }
    val colors = MaterialTheme.colorScheme
    val tablet = LocalConfiguration.current.screenWidthDp >= 600
    val searchField: @Composable () -> Unit = {
        OutlinedTextField(
            value = query, onValueChange = { query = it }, singleLine = true,
            modifier = if (tablet) Modifier.width(280.dp) else Modifier.fillMaxWidth(),
            placeholder = { Text("搜索笔记") },
            leadingIcon = { Icon(Icons.Default.Search, null) },
            trailingIcon = {
                if (query.isNotEmpty()) IconButton(onClick = { query = "" }) {
                    Icon(Icons.Default.Close, "清除搜索")
                }
            },
            shape = RoundedCornerShape(32.dp),
            colors = OutlinedTextFieldDefaults.colors(
                unfocusedBorderColor = Color.Transparent,
                unfocusedContainerColor = colors.surfaceContainerHigh,
                focusedContainerColor = colors.surface,
            ),
        )
    }
    Scaffold { padding ->
        Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.TopCenter) {
            LazyVerticalGrid(
                columns = GridCells.Adaptive(if (tablet) 204.dp else 148.dp),
                modifier = Modifier.widthIn(max = 1160.dp).fillMaxSize(),
                contentPadding = PaddingValues(if (tablet) 36.dp else 16.dp),
                horizontalArrangement = Arrangement.spacedBy(20.dp),
                verticalArrangement = Arrangement.spacedBy(18.dp),
            ) {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Image(painterResource(R.drawable.mathnote), null, Modifier.size(36.dp))
                        Text("MathNote", Modifier.weight(1f).padding(start = 10.dp),
                            style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                        if (tablet) searchField()
                    }
                }
                if (!tablet) item(span = { GridItemSpan(maxLineSpan) }) { searchField() }
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Column {
                        if (persistenceFailed) Text("保存失败，请检查设备存储空间", color = colors.error)
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(if (query.isBlank()) "笔记库" else "搜索结果", Modifier.weight(1f),
                                style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
                            Box {
                                var sorting by remember { mutableStateOf(false) }
                                TextButton(onClick = { sorting = true }) {
                                    Text(if (alphabetical) "按名称排列" else "上次编辑优先")
                                    Icon(Icons.Default.ArrowDropDown, "排序方式")
                                }
                                DropdownMenu(expanded = sorting, onDismissRequest = { sorting = false },
                                    containerColor = colors.surface, shape = RoundedCornerShape(16.dp)) {
                                    DropdownMenuItem(text = { Text("上次编辑优先") }, onClick = { alphabetical = false; sorting = false })
                                    DropdownMenuItem(text = { Text("按名称排列") }, onClick = { alphabetical = true; sorting = false })
                                }
                            }
                        }
                    }
                }
                if (query.isBlank()) item {
                    Surface(onClick = onCreate, color = Color.Transparent, shape = RoundedCornerShape(16.dp)) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Box(Modifier.fillMaxWidth().height(if (tablet) 244.dp else 180.dp)
                                .background(colors.primary.copy(alpha = .09f), RoundedCornerShape(24.dp)),
                                contentAlignment = Alignment.Center) {
                                Image(painterResource(R.drawable.cover_orbit), null,
                                    Modifier.height(if (tablet) 194.dp else 144.dp).aspectRatio(148f/210)
                                        .shadow(6.dp, RoundedCornerShape(6.dp)))
                            }
                            Row(Modifier.padding(top = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Default.Add, null, Modifier.size(20.dp), tint = colors.primary)
                                Text("新建笔记", color = colors.primary, style = MaterialTheme.typography.titleMedium)
                            }
                            Text("空白竖版 · A4", style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
                        }
                    }
                }
                if (matches.isEmpty()) item(span = { GridItemSpan(maxLineSpan) }) {
                    Column(Modifier.padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text("没有匹配的笔记", color = colors.onSurfaceVariant)
                        TextButton(onClick = { query = "" }) { Text("清除搜索") }
                    }
                }
                items(matches, key = { it.id }) { notebook ->
                    Surface(onClick = { onSelect(notebook.id) }, color = Color.Transparent, shape = RoundedCornerShape(16.dp)) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Box(Modifier.fillMaxWidth().height(if (tablet) 244.dp else 180.dp)
                                .background(colors.surfaceContainer, RoundedCornerShape(24.dp)),
                                contentAlignment = Alignment.Center) {
                                PagePreview(notebook.pages.first(), Modifier.width(if (tablet) 136.dp else 100.dp)
                                    .shadow(5.dp, RoundedCornerShape(3.dp)))
                            }
                            Text(notebook.name, Modifier.padding(top = 12.dp), style = MaterialTheme.typography.titleMedium,
                                maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text("${notebook.pages.size} 页" + if (notebook.id == currentNotebookId) " · 上次编辑" else "",
                                style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
                        }
                    }
                }
            }
        }
    }
}

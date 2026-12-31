package cn.mathnote

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import cn.mathnote.ink.InkBrush

@Composable
internal fun ToolButton(icon: Int, label: String, enabled: Boolean = true, selected: Boolean = false,
                        action: () -> Unit) {
    val scheme = MaterialTheme.colorScheme
    IconButton(onClick = action, enabled = enabled, modifier = Modifier.size(48.dp),
        colors = IconButtonDefaults.iconButtonColors(
            containerColor = if (selected) scheme.secondaryContainer else Color.Transparent,
            contentColor = if (selected) scheme.onSecondaryContainer else scheme.onSurfaceVariant
        )) {
        Icon(painterResource(icon), label, Modifier.size(23.dp),
            tint = if (selected) MaterialTheme.colorScheme.primary else LocalContentColor.current)
    }
}

@Composable
internal fun ToolTray(floating: Boolean = false, content: @Composable RowScope.() -> Unit) {
    Surface(shape = CircleShape, shadowElevation = if (floating) 2.dp else 0.dp,
        color = if (floating) MaterialTheme.colorScheme.surfaceContainerLowest else Color.Transparent) {
        Row(Modifier.height(62.dp).padding(horizontal = if (floating) 12.dp else 2.dp),
            verticalAlignment = Alignment.CenterVertically, content = content)
    }
}

@Composable
internal fun WritingBar(
    brush: InkBrush?, swatch: Int, colors: List<Color>, width: Float, compact: Boolean, narrow: Boolean,
    onBrush: (InkBrush?) -> Unit, onColor: (Int) -> Unit, onWidth: (Float) -> Unit,
) {
    var settings by remember { mutableStateOf(false) }
    val nibs = listOf(R.drawable.nib_pen, R.drawable.nib_ballpoint, R.drawable.nib_fountain,
        R.drawable.nib_highlighter, R.drawable.nib_eraser)
    val label = brush?.label ?: "橡皮"
    val sizes = if (brush == null) listOf(10f, 20f, 34f) else listOf(.6f, 1f, 1.8f)
    val accent = MaterialTheme.colorScheme.primary
    val active = brush?.ordinal ?: 4
    val unit = if (compact || narrow) 40.dp else 48.dp
    ToolTray(floating = true) {
        Row(Modifier.horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically) {
            nibs.forEachIndexed { index, id ->
                val tool = InkBrush.entries.getOrNull(index)
                val lift by animateDpAsState(if (index == active) 4.dp else 13.dp, label = "笔尖")
                Box(Modifier.size(unit, 62.dp).clipToBounds().clickable {
                    if (tool == brush) settings = true else onBrush(tool)
                }.semantics { selected = index == active }, contentAlignment = Alignment.TopCenter) {
                    if (index == active) Box(Modifier.padding(top = 3.dp).size(38.dp, 59.dp)
                        .background(MaterialTheme.colorScheme.primary.copy(alpha = .12f),
                            RoundedCornerShape(topStart = 19.dp, topEnd = 19.dp)))
                    Image(painterResource(id), tool?.label ?: "橡皮",
                        Modifier.offset(y = lift + 2.dp).width(40.dp).requiredHeight(66.dp),
                        contentScale = ContentScale.FillBounds)
                }
            }
            if (!narrow || brush == null) VerticalDivider(Modifier.padding(horizontal = 6.dp).height(22.dp))
            if (!narrow || brush == null) sizes.forEachIndexed { index, value ->
                val chosen = value == width
                Box(Modifier.size(unit, 48.dp).clickable { onWidth(value) }
                    .semantics { selected = chosen; contentDescription = "笔画${listOf("细", "中", "粗")[index]}" },
                    contentAlignment = Alignment.Center) {
                    if (chosen) Box(Modifier.size(34.dp).background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(12.dp)))
                    Box(Modifier.size((5 + 4 * index).dp).background(
                        if (chosen) MaterialTheme.colorScheme.onPrimaryContainer else MaterialTheme.colorScheme.onSurfaceVariant, CircleShape))
                }
            }
            if (brush != null) {
                VerticalDivider(Modifier.padding(horizontal = 6.dp).height(22.dp))
                colors.forEachIndexed { index, color ->
                    Box(Modifier.size(unit, 48.dp).clickable { onColor(index) }
                        .semantics { selected = swatch == index; contentDescription = listOf("黑色","蓝色","红色","绿色","黄色")[index] },
                        contentAlignment = Alignment.Center) {
                        Box(Modifier.size(30.dp).border(2.dp, if (swatch == index) color else Color.Transparent, CircleShape)
                            .padding(4.dp).background(color, CircleShape))
                    }
                }
            }
        }
        DropdownMenu(expanded = settings, onDismissRequest = { settings = false },
            containerColor = MaterialTheme.colorScheme.surface,
            shape = RoundedCornerShape(20.dp), modifier = Modifier.width(280.dp)) {
            Column(Modifier.padding(horizontal = 20.dp, vertical = 10.dp)) {
                Text(label, style = MaterialTheme.typography.titleMedium)
                Text(if (brush == null) "擦除半径 ${width.toInt()}" else "笔画粗细  %.2f ×".format(width),
                    style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(top = 12.dp))
                Slider(value = width, onValueChange = onWidth,
                    valueRange = if (brush == null) 5f..45f else .35f..2.6f)
                Row(Modifier.fillMaxWidth().height(40.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (brush == null) Box(Modifier.size(width.dp).border(1.dp, accent, CircleShape))
                    else Box(Modifier.fillMaxWidth().height((width * if (brush == InkBrush.Highlighter) 10 else 4).dp)
                        .background(colors[swatch], CircleShape))
                }
            }
        }
    }
}

package cn.mathnote

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import cn.mathnote.ink.InkBrush

@Composable
internal fun ToolButton(icon: Int, label: String, enabled: Boolean = true, selected: Boolean = false,
                        action: () -> Unit) {
    val scheme = MaterialTheme.colorScheme
    IconButton(onClick = action, enabled = enabled, modifier = Modifier.size(48.dp).semantics { this.selected = selected },
        colors = IconButtonDefaults.iconButtonColors(
            containerColor = if (selected) scheme.secondaryContainer else Color.Transparent,
            contentColor = if (selected) scheme.onSecondaryContainer else scheme.onSurfaceVariant
        )) {
        Icon(painterResource(icon), label, Modifier.size(23.dp))
    }
}

@Composable
internal fun ToolTray(content: @Composable RowScope.() -> Unit) {
    Row(Modifier.height(52.dp), verticalAlignment = Alignment.CenterVertically, content = content)
}

private val nibs = listOf(R.drawable.nib_pen, R.drawable.nib_ballpoint, R.drawable.nib_fountain,
    R.drawable.nib_highlighter, R.drawable.nib_eraser)
private val masks = listOf(R.drawable.nib_pen_ink, R.drawable.nib_ballpoint_ink,
    R.drawable.nib_fountain_ink, R.drawable.nib_highlighter_ink)
private val colorNames = listOf("黑色", "蓝色", "红色", "绿色", "黄色")

@Composable
private fun Nib(index: Int, ink: Color, active: Boolean, onClick: () -> Unit) {
    val tool = InkBrush.entries.getOrNull(index)
    val lift by animateDpAsState(if (active) 3.dp else 14.dp, label = "笔尖")
    Box(Modifier.size(48.dp, 52.dp).clipToBounds().clickable(role = Role.Button, onClick = onClick)
        .semantics { selected = active }, contentAlignment = Alignment.TopCenter) {
        val art = Modifier.offset(y = lift).size(31.dp, 51.dp)
        Image(painterResource(nibs[index]), tool?.label ?: "橡皮", art, contentScale = ContentScale.FillBounds)
        if (tool != null) {
            Image(painterResource(masks[index]), null, art, contentScale = ContentScale.FillBounds,
                colorFilter = ColorFilter.tint(ink))
        }
    }
}

@Composable
private fun WidthPresets(erasing: Boolean, width: Float, onWidth: (Float) -> Unit) {
    val scheme = MaterialTheme.colorScheme
    val sizes = if (erasing) listOf(10f, 20f, 34f) else listOf(.6f, 1f, 1.8f)
    sizes.forEachIndexed { index, value ->
        val chosen = value == width
        val ink = if (chosen) scheme.onSecondaryContainer else scheme.onSurfaceVariant
        IconButton(onClick = { onWidth(value) }, modifier = Modifier.size(48.dp).semantics {
            selected = chosen
            contentDescription = if (erasing) "擦除半径 ${value.toInt()}" else "笔画${listOf("细", "中", "粗")[index]}"
        }) {
            Box(Modifier.size(36.dp, 32.dp).background(
                if (chosen) scheme.secondaryContainer else Color.Transparent, RoundedCornerShape(12.dp)),
                contentAlignment = Alignment.Center) {
                if (erasing) Box(Modifier.size((value / 2).dp).border(1.5.dp, ink, CircleShape))
                else Box(Modifier.size(19.dp, (value * 3).dp).background(ink, CircleShape))
            }
        }
    }
}

@Composable
private fun ColorPresets(colors: List<Color>, swatch: Int, onColor: (Int) -> Unit) {
    val outline = MaterialTheme.colorScheme.onSurface
    colors.forEachIndexed { index, color ->
        IconButton(onClick = { onColor(index) }, modifier = Modifier.size(48.dp).semantics {
            selected = swatch == index
            contentDescription = colorNames[index]
        }) {
            Box(Modifier.size(28.dp).border(1.5.dp, if (swatch == index) outline else Color.Transparent, CircleShape)
                .padding(4.dp).background(color, CircleShape).border(.75.dp, outline.copy(alpha = .2f), CircleShape))
        }
    }
}

@Composable
internal fun WritingBar(
    brush: InkBrush?, swatches: IntArray, colors: List<Color>, width: Float, modifier: Modifier = Modifier,
    selecting: Boolean,
    onBrush: (InkBrush?) -> Unit, onColor: (Int) -> Unit, onWidth: (Float) -> Unit,
) {
    var settings by remember { mutableStateOf(false) }
    val erasing = brush == null
    val swatch = swatches[brush?.ordinal ?: 0]
    val accent = MaterialTheme.colorScheme.primary
    val sizeLabel = if (erasing) "擦除半径 ${width.toInt()}" else "笔画粗细 %.2f×".format(width)
    BoxWithConstraints(modifier) {
        // Five tools, three weights, five colors and two dividers.
        // Collapse presets before reducing a 48 dp target or moving a pen.
        val showWidths = maxWidth >= 458.dp
        val showColors = maxWidth >= 650.dp
        ToolTray {
            Row(Modifier.horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically) {
                nibs.indices.forEach { index ->
                    val tool = InkBrush.entries.getOrNull(index)
                    Nib(index, if (tool == null) Color.Transparent else colors[swatches[index]], tool == brush && !selecting) {
                        if (tool == brush && !selecting) settings = true else onBrush(tool)
                    }
                }
                VerticalDivider(Modifier.padding(horizontal = 6.dp).height(22.dp))
                if (showWidths) {
                    WidthPresets(erasing, width, onWidth)
                    VerticalDivider(Modifier.padding(horizontal = 6.dp).height(22.dp))
                }
                if (!showColors) {
                    IconButton(onClick = { settings = true }, modifier = Modifier.size(48.dp).semantics {
                        contentDescription = if (erasing) "调整橡皮大小" else "调整笔色和粗细"
                    }) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            if (erasing) Box(Modifier.size(19.dp).border(1.5.dp, accent, CircleShape))
                            else Box(Modifier.size(19.dp).background(colors[swatch], CircleShape)
                                .border(.75.dp, MaterialTheme.colorScheme.outlineVariant, CircleShape))
                            Icon(Icons.Default.ArrowDropDown, null, Modifier.size(18.dp))
                        }
                    }
                } else if (erasing) {
                    Row(Modifier.width(240.dp).padding(horizontal = 12.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Slider(width, onWidth, Modifier.weight(1f).semantics { contentDescription = "擦除半径" },
                            valueRange = 5f..45f)
                        Text(width.toInt().toString(), Modifier.padding(start = 12.dp).width(28.dp),
                            style = MaterialTheme.typography.labelLarge)
                    }
                } else {
                    ColorPresets(colors, swatch, onColor)
                }
            }
        }
        DropdownMenu(expanded = settings, onDismissRequest = { settings = false },
            containerColor = MaterialTheme.colorScheme.surfaceContainer,
            shape = RoundedCornerShape(20.dp), modifier = Modifier.width(280.dp)) {
            Column(Modifier.padding(horizontal = 20.dp, vertical = 10.dp)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(brush?.label ?: "橡皮", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    Text(sizeLabel, style = MaterialTheme.typography.bodyMedium)
                }
                Box(Modifier.fillMaxWidth().padding(vertical = 12.dp).height(56.dp)
                    .background(Color.White, RoundedCornerShape(12.dp)), contentAlignment = Alignment.Center) {
                    if (erasing) Box(Modifier.size(width.dp).border(1.dp, Color.DarkGray, CircleShape))
                    else Box(Modifier.fillMaxWidth(.8f).height((width * if (brush == InkBrush.Highlighter) 10 else 4).dp)
                        .background(colors[swatch].copy(alpha = if (brush == InkBrush.Highlighter) .45f else 1f), CircleShape))
                }
                Slider(value = width, onValueChange = onWidth, modifier = Modifier.semantics { contentDescription = sizeLabel },
                    valueRange = if (erasing) 5f..45f else .35f..2.6f)
                Row { WidthPresets(erasing, width, onWidth) }
                if (!erasing) Row { ColorPresets(colors, swatch, onColor) }
            }
        }
    }
}

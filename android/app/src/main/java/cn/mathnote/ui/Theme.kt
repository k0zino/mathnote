package cn.mathnote.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.ui.platform.LocalContext
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

@Composable
fun MathNoteTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val context = LocalContext.current
    val colors = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        if (dark) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)
    } else if (dark) darkColorScheme(
        primary = Color(0xFFAAC7FF),
        background = Color(0xFF11192A),
        surface = Color(0xFF1C263A),
        secondaryContainer = Color(0xFF304779),
        onSecondaryContainer = Color.White,
    ) else lightColorScheme(
        primary = Color(0xFF3B64DC),
        background = Color(0xFFF7F9FD),
        onBackground = Color(0xFF18243C),
        surface = Color.White,
        onSurface = Color(0xFF18243C),
        onSurfaceVariant = Color(0xFF52617A),
        secondaryContainer = Color(0xFFE2EDFF),
        onSecondaryContainer = Color(0xFF244BB9),
        outlineVariant = Color(0xFFD4DBE7),
    )
    MaterialTheme(colorScheme = colors, content = content)
}

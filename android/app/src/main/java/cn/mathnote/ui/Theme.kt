package cn.mathnote.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.ui.platform.LocalContext
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import cn.mathnote.R

// Keep Material's type scale, text scaling and system fallback for CJK.
@OptIn(ExperimentalTextApi::class)
private val adwaita = FontFamily((100..900 step 100).map { weight ->
    Font(R.font.adwaita_sans, weight = FontWeight(weight),
        variationSettings = FontVariation.Settings(FontVariation.weight(weight)))
})
private val typeScale = Typography().run {
    copy(
        displayLarge = displayLarge.copy(fontFamily = adwaita),
        displayMedium = displayMedium.copy(fontFamily = adwaita),
        displaySmall = displaySmall.copy(fontFamily = adwaita),
        headlineLarge = headlineLarge.copy(fontFamily = adwaita),
        headlineMedium = headlineMedium.copy(fontFamily = adwaita),
        headlineSmall = headlineSmall.copy(fontFamily = adwaita),
        titleLarge = titleLarge.copy(fontFamily = adwaita),
        titleMedium = titleMedium.copy(fontFamily = adwaita),
        titleSmall = titleSmall.copy(fontFamily = adwaita),
        bodyLarge = bodyLarge.copy(fontFamily = adwaita),
        bodyMedium = bodyMedium.copy(fontFamily = adwaita),
        bodySmall = bodySmall.copy(fontFamily = adwaita),
        labelLarge = labelLarge.copy(fontFamily = adwaita),
        labelMedium = labelMedium.copy(fontFamily = adwaita),
        labelSmall = labelSmall.copy(fontFamily = adwaita),
    )
}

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
    MaterialTheme(colorScheme = colors, typography = typeScale, content = content)
}

package com.qunsheng.billstead.design

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.*
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.model.*

val badge = RoundedCornerShape(4.dp)
val control = RoundedCornerShape(10.dp)
val sheet = RoundedCornerShape(16.dp)
val serif = FontFamily(Font(R.font.source_serif_4_semibold, FontWeight.SemiBold))
val colors @Composable get() = MaterialTheme.colorScheme
val paidColor @Composable get() = if (isSystemInDarkTheme()) Color(0xff34c77b) else Color(0xff157a4b)
val pendingColor @Composable get() = if (isSystemInDarkTheme()) Color(0xfff59e0b) else Color(0xffb45309)

@Composable
fun BillsteadTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val ink = if (dark) Color(0xfff2f4f7) else Color(0xff12171d)
    val palette = if (dark) darkColorScheme(
        background = Color(0xff111417), surface = Color(0xff1a1f24), surfaceVariant = Color(0xff232a31),
        onSurfaceVariant = Color(0xff94a0ad), outlineVariant = Color(0xff2c353e),
        primary = Color(0xff2fa4bd), onPrimary = Color(0xff111417), error = Color(0xfff87171)
    ) else lightColorScheme(
        background = Color(0xfff7f6f2), surface = Color.White, surfaceVariant = Color(0xffefece6),
        onSurfaceVariant = Color(0xff5b6570), outlineVariant = Color(0xffe3dfd7),
        primary = Color(0xff0f5e70), onPrimary = Color.White, error = Color(0xffb91c1c)
    )
    MaterialTheme(colorScheme = palette.copy(onSurface = ink,onBackground = ink),
        shapes = Shapes(badge,control,control,sheet,sheet)) {
        Surface(color = colors.background,modifier = Modifier.fillMaxSize()) {
            Box(Modifier.safeDrawingPadding().imePadding()) { content() }
        }
    }
}

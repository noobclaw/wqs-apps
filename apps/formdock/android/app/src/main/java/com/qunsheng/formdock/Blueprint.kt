package com.qunsheng.formdock

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.ChevronRight
import androidx.compose.material.icons.outlined.Draw
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource as tr
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.qunsheng.formdock.R

val micro = RoundedCornerShape(2.dp)
val corner = RoundedCornerShape(8.dp)
val panel = RoundedCornerShape(14.dp)
val display = FontFamily(Font(R.font.bricolage_grotesque_semibold, FontWeight.SemiBold))
val digits = TextStyle(fontFeatureSettings = "tnum", fontWeight = FontWeight.Medium)
val colors @Composable get() = MaterialTheme.colorScheme
val large @Composable get() = LocalDensity.current.fontScale >= 1.4f
val signed @Composable get() = colors.tertiary
val blank @Composable get() = colors.secondary

@Composable fun Blueprint(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val palette = if (dark) darkColorScheme(
        background = Color(0xff121417), surface = Color(0xff1b1f25), surfaceVariant = Color(0xff242a32),
        onBackground = Color(0xfff3f4f6), onSurface = Color(0xfff3f4f6), onSurfaceVariant = Color(0xff9ca3af),
        outlineVariant = Color(0xff2e3540), primary = Color(0xffe3af3c), onPrimary = Color(0xff171a1f),
        tertiary = Color(0xff34d399), secondary = Color(0xfffbbf24), error = Color(0xfff87171)
    ) else lightColorScheme(
        background = Color(0xfff8f7f4), surface = Color.White, surfaceVariant = Color(0xffefece5),
        onBackground = Color(0xff171a1f), onSurface = Color(0xff171a1f), onSurfaceVariant = Color(0xff5e6570),
        outlineVariant = Color(0xffdfdcd4), primary = Color(0xff9a6b10), onPrimary = Color.White,
        tertiary = Color(0xff1d6f42), secondary = Color(0xffb45309), error = Color(0xffb91c1c)
    )
    MaterialTheme(colorScheme = palette, shapes = Shapes(extraSmall=micro,small=corner,medium=panel), content=content)
}

fun Modifier.grid(color: Color) = drawBehind {
    val gap = 10.dp.toPx()
    var x = gap / 2
    while (x < size.width) {
        var y = gap / 2
        while (y < size.height) {
            drawCircle(color, .65.dp.toPx(), Offset(x,y))
            y += gap
        }
        x += gap
    }
}

@Composable fun Heading(value: String, size: Int = 25, modifier: Modifier = Modifier) {
    val measurer = rememberTextMeasurer()
    val base = LocalTextStyle.current.copy(fontFamily=display, fontWeight=FontWeight.SemiBold,
        fontSize=size.sp, lineHeight=(size+4).sp, letterSpacing=(-.6).sp)
    BoxWithConstraints(modifier) {
        val available = constraints.maxWidth
        val longest = value.split(' ').maxOfOrNull { measurer.measure(it, style=base, softWrap=false).size.width } ?: 0
        val factor = (available.toFloat() / longest.coerceAtLeast(1)).coerceIn(.72f, 1f)
        val title = base.copy(fontSize=(size * factor).sp, lineHeight=((size + 4) * factor).sp)
        val overflow = longest * factor > available
        Text(value, if (overflow) Modifier.horizontalScroll(rememberScrollState()) else Modifier, style=title)
    }
}

@Composable fun Action(label: String, modifier: Modifier = Modifier, icon: ImageVector? = null,
                      fill: Color = colors.primary, ink: Color = colors.onPrimary,
                      enabled: Boolean = true, click: () -> Unit) {
    Button(click, modifier.heightIn(min=52.dp), enabled=enabled, shape=corner,
        contentPadding=PaddingValues(horizontal=10.dp, vertical=9.dp),
        colors=ButtonDefaults.buttonColors(containerColor=fill, contentColor=ink)) {
        if (icon != null && !large) {
            Icon(icon, null, Modifier.size(20.dp))
            Spacer(Modifier.width(7.dp))
        }
        if (large) {
            Text(label, fontWeight=FontWeight.SemiBold, fontSize=16.sp)
        } else {
            val measurer = rememberTextMeasurer()
            val style = LocalTextStyle.current.copy(fontSize=16.sp, fontWeight=FontWeight.SemiBold)
            BoxWithConstraints {
                val natural = measurer.measure(label, style=style, softWrap=false).size.width.coerceAtLeast(1)
                val scale = (constraints.maxWidth.toFloat() / natural).coerceIn(.75f, 1f)
                Text(label, style=style, fontSize=(16 * scale).sp, maxLines=1, softWrap=false,
                    overflow=TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable fun Tool(icon: ImageVector, label: String, enabled: Boolean = true, click: () -> Unit) {
    IconButton(click, enabled=enabled) { Icon(icon, label) }
}

@Composable fun Sheet(vm: Workspace, title: String, body: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().imePadding()) {
        Row(Modifier.padding(8.dp), verticalAlignment=Alignment.CenterVertically) {
            Tool(Icons.AutoMirrored.Outlined.ArrowBack, tr(R.string.back)) { vm.back() }
            Heading(title)
        }
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=18.dp),
            verticalArrangement=Arrangement.spacedBy(10.dp)) {
            body()
            Spacer(Modifier.height(24.dp))
        }
    }
}

@Composable fun Link(label: String, detail: String = "", icon: ImageVector? = null, click: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(corner).clickable(onClick=click).heightIn(min=54.dp)
        .padding(horizontal=6.dp,vertical=8.dp), verticalAlignment=Alignment.CenterVertically) {
        if (icon != null) Icon(icon,null,Modifier.padding(end=12.dp), tint=colors.primary)
        Column(Modifier.weight(1f)) {
            Text(label,fontWeight=FontWeight.Medium)
            if (detail.isNotBlank()) Text(detail, color=colors.onSurfaceVariant, fontSize=14.sp)
        }
        Icon(Icons.Outlined.ChevronRight,null,tint=colors.onSurfaceVariant)
    }
}

@Composable fun DocumentInspectionBar(info: Inspection, current: Int = 0, jump: (Int) -> Unit) {
    val brass = colors.primary
    val amber = blank
    val scroll = rememberScrollState()
    val density = LocalDensity.current
    val width = if (large) 110.dp else 72.dp
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val cell = maxOf(width, (maxWidth - 6.dp * (info.marks.size - 1)) / info.marks.size)
        LaunchedEffect(current, cell) {
            if (current > 0) scroll.scrollTo(with(density) { ((cell+6.dp)*(current-1)).roundToPx() })
        }
        Row(Modifier.horizontalScroll(scroll),horizontalArrangement=Arrangement.spacedBy(6.dp)) {
            info.marks.forEachIndexed { index, mark ->
                val page = index+1
                val empty = mark == Mark.BLANK
                val fill = when(mark) {
                    Mark.BLANK -> amber.copy(alpha=.08f)
                    Mark.SIGNED -> brass
                    Mark.FILLED -> Color(0xff303946)
                }
                val ink = if (empty) amber else if (mark == Mark.SIGNED) colors.onPrimary else Color.White
                Box(Modifier.width(cell).height(if (large) 62.dp else 48.dp)
                    .then(if (current == page) Modifier.border(1.dp,brass,micro) else Modifier)
                    .padding(2.dp).clip(micro).background(fill).clickable { jump(page) }
                    .testTag("page-$page"),contentAlignment=Alignment.Center) {
                    Canvas(Modifier.matchParentSize()) {
                        val step = 5.dp.toPx()
                        if (empty) {
                            drawRect(amber,style=Stroke(2f,pathEffect=PathEffect.dashPathEffect(floatArrayOf(step,step/2))))
                            clipRect {
                                var x = 0f
                                while (x < size.width + size.height) {
                                    drawLine(amber.copy(alpha=.25f),Offset(x,0f),Offset(x-size.height,size.height))
                                    x += step
                                }
                            }
                        } else {
                            for (n in 1..(size.width/step).toInt()) {
                                val tick = if (n%4 == 0) step else step*.5f
                                drawLine(ink.copy(alpha=.55f),Offset(n*step,size.height-tick),Offset(n*step,size.height))
                            }
                        }
                    }
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Text(page.toString().padStart(2,'0'),style=digits,color=ink,fontSize=14.sp)
                        Spacer(Modifier.width(4.dp))
                        if (mark == Mark.FILLED) Text("Aa",color=ink,fontSize=12.sp)
                        else Icon(if (empty) Icons.Outlined.ErrorOutline else Icons.Outlined.Draw,
                            tr(if (empty) R.string.blank else R.string.signed), Modifier.size(17.dp), tint=ink)
                    }
                }
            }
        }
    }
}

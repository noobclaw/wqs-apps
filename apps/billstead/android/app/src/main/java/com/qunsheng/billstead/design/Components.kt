package com.qunsheng.billstead.design

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.model.*
import java.math.BigDecimal

@Composable
fun Display(value: String, size: Int = 32, modifier: Modifier = Modifier) {
    Text(value,modifier,fontFamily = serif,fontWeight = FontWeight.SemiBold,
        fontSize = size.sp, lineHeight = (size + 5).sp, style = TextStyle(fontFeatureSettings = "tnum"))
}

@Composable
fun Money(value: BigDecimal, code: String, size: Int = 16, large: Boolean = false) {
    val label = value.display(code, LocalLocale.current)
    if (large) Display(label,size)
    else Text(label,fontWeight = FontWeight.SemiBold,fontSize = size.sp,
        style = TextStyle(fontFeatureSettings = "tnum"))
}

@Composable
fun Hairline() = HorizontalDivider(thickness = Dp.Hairline,color = colors.outlineVariant)

@Composable
fun Glyph(icon: ImageVector, name: Int, click: () -> Unit) {
    IconButton(onClick = click) { Icon(icon,s(name)) }
}

@Composable
fun Header(title: String, back: () -> Unit, actions: @Composable RowScope.() -> Unit = {}) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp).heightIn(min = 60.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Glyph(Icons.AutoMirrored.Outlined.ArrowBack,R.string.back,back)
        Text(title,Modifier.weight(1f),fontWeight = FontWeight.SemiBold,fontSize = 19.sp)
        actions()
    }
    Hairline()
}

@Composable
fun Action(text: String, modifier: Modifier = Modifier, secondary: Boolean = false,
           enabled: Boolean = true, singleLine: Boolean = false, minHeight: Dp = 54.dp, click: () -> Unit) {
    Button(onClick = click,modifier = modifier.heightIn(min = minHeight),enabled = enabled,
        shape = control,contentPadding = PaddingValues(horizontal = 12.dp, vertical = 12.dp),
        colors = if (secondary) ButtonDefaults.buttonColors(colors.surfaceVariant,colors.primary)
            else ButtonDefaults.buttonColors()) {
        Text(text,fontWeight = FontWeight.SemiBold,fontSize = 16.sp,
            maxLines = if (singleLine) 1 else Int.MAX_VALUE, softWrap = !singleLine,
            overflow = if (singleLine) TextOverflow.Ellipsis else TextOverflow.Clip)
    }
}

@Composable
fun Field(label: Int, value: String, modifier: Modifier = Modifier, decimal: Boolean = false,
          enabled: Boolean = true, change: (String) -> Unit) {
    OutlinedTextField(value, { input ->
        val normalized = if (decimal) input.replace(',','.').replace('٫','.') else input
        if (!decimal || normalized.isEmpty() || normalized.decimalValid()) change(normalized)
    }, modifier.fillMaxWidth(),enabled = enabled,label = { Text(s(label)) },shape = control,
        singleLine = decimal, keyboardOptions = KeyboardOptions(
            keyboardType = if (decimal) KeyboardType.Decimal else KeyboardType.Text))
}

@Composable
fun Choice(title: String, options: List<String>, selected: Int, click: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        TextButton({ open = true }) { Text(title + "  ▾") }
        DropdownMenu(open,{ open = false }) {
            options.forEachIndexed { index, item ->
                DropdownMenuItem(text = { Text(item + if (index == selected) "  ✓" else "") },
                    onClick = { open = false; click(index) })
            }
        }
    }
}

fun Kind.label() = when (this) {
    Kind.INVOICE -> R.string.invoice
    Kind.ESTIMATE -> R.string.estimate
    Kind.RECEIPT -> R.string.receipt
}

@Composable
fun StatusBadge(status: Status) {
    val (text, color) = when (status) {
        Status.DRAFT -> R.string.draft to colors.onSurfaceVariant
        Status.ESTIMATE -> R.string.estimate to colors.primary
        Status.CONVERTED -> R.string.converted to colors.primary
        Status.PARTIAL -> R.string.partial to pendingColor
        Status.PENDING -> R.string.pending to pendingColor
        Status.OVERDUE -> R.string.overdue to colors.error
        Status.PAID -> R.string.paid to paidColor
        Status.RECEIPT -> R.string.receipt to colors.primary
    }
    Text(s(text),Modifier.background(color.copy(alpha=.09f),badge).padding(horizontal=7.dp,vertical=2.dp),
        color=color,fontSize=11.sp,lineHeight=15.sp,fontWeight=FontWeight.SemiBold)
}

@Composable
fun Confirm(title: Int, cancel: () -> Unit, confirm: () -> Unit) {
    AlertDialog(onDismissRequest=cancel,title={ Text(s(title)) },
        confirmButton = { TextButton(confirm) { Text(s(R.string.confirm)) } },
        dismissButton = { TextButton(cancel) { Text(s(R.string.cancel)) } })
}

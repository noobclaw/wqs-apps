package com.qunsheng.billstead.design

import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.model.*
import java.math.BigDecimal
import java.math.RoundingMode

enum class Filter(val title: Int) {
    ALL(R.string.all), UNPAID(R.string.unpaid), OVERDUE(R.string.overdue), PAID(R.string.paid),
    ESTIMATES(R.string.estimates), PENDING(R.string.pending);

    fun accepts(e: Entry) = when (this) {
        ALL -> true
        UNPAID -> e.status() in listOf(Status.OVERDUE,Status.PENDING,Status.PARTIAL)
        OVERDUE -> e.status() == Status.OVERDUE
        PAID -> e.status() == Status.PAID
        ESTIMATES -> e.doc.kind == Kind.ESTIMATE
        PENDING -> e.status() in listOf(Status.PENDING,Status.PARTIAL)
    }
}

@Composable
fun ReceivablesLedgerBar(data: Receivables, filter: (Filter) -> Unit) {
    val values = listOf(data.paid,data.pending,data.overdue)
    val shades = listOf(paidColor,pendingColor,colors.error)
    val filters = listOf(Filter.PAID,Filter.PENDING,Filter.OVERDUE)
    val total = data.paid + data.outstanding
    // Convert only dimensionless plot coordinates to pixels.
    val ends = values.runningFold(BigDecimal.ZERO,BigDecimal::add).drop(1).map {
        if (total.signum() == 0) 0f else it.divide(total,7,RoundingMode.HALF_UP).toFloat()
    }
    Box(Modifier.fillMaxWidth().height(44.dp).pointerInput(ends) {
        detectTapGestures { point ->
            val i = ends.indexOfFirst { it * size.width > point.x }
            if (i >= 0) filter(filters[i])
        }
    },contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxWidth().height(12.dp).clip(badge).background(colors.surfaceVariant)) {
            var left = 0f
            ends.forEachIndexed { i, end ->
                val x = end * size.width
                if (x > left) {
                    drawRect(shades[i],Offset(left,0f),Size(x-left,size.height))
                    if (left > 0) drawLine(Color.White,Offset(left,0f),Offset(left,size.height),2.dp.toPx())
                    left = x
                }
            }
        }
    }
    Row(Modifier.fillMaxWidth()) {
        filters.forEachIndexed { i, f ->
            Column(Modifier.weight(1f).clickable { filter(f) }.heightIn(min = 48.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(8.dp).background(shades[i],badge))
                    Text(s(f.title),Modifier.padding(start = 6.dp),fontSize = 12.sp,color = colors.onSurfaceVariant)
                }
                Money(values[i],data.code,15)
            }
        }
    }
}

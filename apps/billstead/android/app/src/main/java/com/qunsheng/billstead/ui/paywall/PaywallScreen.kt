package com.qunsheng.billstead.ui.paywall

import android.app.Activity
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.design.*
import com.qunsheng.billstead.model.*
import com.qunsheng.billstead.ui.*

@Composable
fun PaywallScreen(activity: Activity, vm: BillsteadModel) {
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal=20.dp,vertical=12.dp),
        verticalArrangement=Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment=Alignment.CenterVertically) {
            Display(s(R.string.app_name),28,Modifier.weight(1f))
            Glyph(Icons.Outlined.Close,R.string.back,vm::closePro)
        }
        Hairline()
        Text(s(R.string.quota,vm.quota.used.size.coerceAtMost(3)),color=colors.primary)
        Display(s(R.string.forever),40)
        val perks = listOf(
            Triple(Icons.Outlined.Description,R.string.unlimited,R.string.no_sub),
            Triple(Icons.Outlined.Print,R.string.pdf_benefit,R.string.clean_pdf),
            Triple(Icons.Outlined.People,R.string.directory_benefit,R.string.csv_benefit),
            Triple(Icons.Outlined.Inventory2,R.string.backups,R.string.ownership))
        perks.forEach { (icon,title,subtitle) ->
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
                Icon(icon,null,tint=colors.primary)
                Column(Modifier.padding(start=16.dp)) {
                    Text(s(title),fontWeight=FontWeight.SemiBold)
                    Text(s(subtitle),color=colors.onSurfaceVariant,fontSize=13.sp)
                }
            }
            Hairline()
        }
        val accent = colors.primary
        Box(Modifier.fillMaxWidth().background(colors.surface,control).border(1.dp,colors.outlineVariant,control)) {
            Canvas(Modifier.align(Alignment.CenterEnd).size(116.dp,96.dp)) {
                repeat(36) { rotate(it*5f) {
                    drawOval(accent.copy(alpha=.28f),size=androidx.compose.ui.geometry.Size(size.width,size.height*.55f),
                        topLeft=androidx.compose.ui.geometry.Offset(0f,size.height*.225f),style=Stroke(1f))
                } }
            }
            Column(Modifier.padding(14.dp)) {
                Text(s(R.string.pro))
                val price = vm.billing.price
                when {
                    price != null -> Display(price,32)
                    vm.billing.loading -> CircularProgressIndicator(Modifier.size(32.dp))
                    else -> {
                        Display(s(R.string.store_error),18)
                        TextButton({ vm.billing.refresh() }) { Text(s(R.string.retry)) }
                    }
                }
                Text(s(R.string.once),color=colors.onSurfaceVariant)
            }
        }
        Text(s(R.string.history),color=colors.onSurfaceVariant,fontSize=13.sp)
        Action(s(R.string.unlock),Modifier.fillMaxWidth(),enabled=vm.billing.price != null) { vm.billing.unlock(activity) }
        Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceEvenly) {
            TextButton({ vm.billing.refresh(true) },Modifier.weight(1f)) { Text(s(R.string.restore)) }
            TextButton({ vm.privacy(activity) },Modifier.weight(1f)) { Text(s(R.string.privacy)) }
        }
    }
}

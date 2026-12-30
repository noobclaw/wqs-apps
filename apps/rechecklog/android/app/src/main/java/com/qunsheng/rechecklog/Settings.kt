package com.qunsheng.rechecklog

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.unit.dp
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.sp

private const val PRIVACY = "https://bigpump.cc/privacy/"
private const val TERMS = "https://play.google.com/about/play-terms/"
private const val MANAGE = "https://play.google.com/store/account/subscriptions?sku=$YEARLY&package=com.qunsheng.rechecklog"
val languages = linkedMapOf(
    "en" to "English", "zh-Hans" to "简体中文", "zh-Hant" to "繁體中文",
    "ja" to "日本語", "ko" to "한국어", "de" to "Deutsch", "fr" to "Français",
    "es" to "Español", "pt-BR" to "Português (Brasil)", "it" to "Italiano"
)

@Composable private fun Setting(id: Int, icon: ImageVector, detail: String = "", click: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = click).padding(horizontal = 11.dp, vertical = 9.dp)
        .heightIn(min = 34.dp), verticalAlignment = Alignment.CenterVertically) {
        val color = when (id) {
            R.string.privacy -> Color(0xff0f8159)
            R.string.rate -> Signal
            else -> Color(0xff244b7a)
        }
        Icon(icon, null, Modifier.background(color, RoundedCornerShape(7.dp)).padding(5.dp).size(19.dp), Color.White)
        Spacer(Modifier.width(10.dp))
        Txt(s(id), 15, modifier = Modifier.weight(1f))
        if (detail.isNotEmpty()) Txt(detail, 13, Slate, modifier = Modifier.widthIn(max = 132.dp))
        if (id == R.string.privacy || id == R.string.terms || id == R.string.manage) {
            Icon(Icons.Rounded.NorthEast, null, Modifier.padding(start = 5.dp).size(17.dp), tint = Slate)
        } else Icon(Icons.Rounded.ChevronRight, null, tint = Slate)
    }
    HorizontalDivider(color = Rule)
}

@Composable private fun SubscriptionMessage() {
    val play = model.play
    if (play.message != 0 && play.message != R.string.unavailable) {
        Txt(s(play.message), 14, Steel, true, modifier = Modifier.padding(5.dp))
    }
}

@Composable fun Settings() {
    val host = LocalHost.current
    val vm = model
    val play = vm.play
    val state = data
    var choose by rememberSaveable { mutableStateOf(false) }
    if (choose) AlertDialog(onDismissRequest = { choose = false },
        title = { Text(s(R.string.language)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                languages.forEach { (code, title) ->
                    TextButton(onClick = { choose = false; vm.change { it.copy(language = code) } },
                        modifier = Modifier.fillMaxWidth().testTag(code)) { Text(title) }
                }
            }
        }, confirmButton = {})
    Sheet(R.string.settings) {
        Row(Modifier.fillMaxWidth().background(Navy, RoundedCornerShape(16.dp)).clickable { vm.go(Screen.PAYWALL) }
            .padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Image(painterResource(R.drawable.prism), null, Modifier.size(48.dp).clip(RoundedCornerShape(11.dp)))
            Column(Modifier.weight(1f).padding(horizontal = 8.dp)) {
                Txt("RecheckLog Pro", 17, Color.White, true)
                val detail = play.price ?: if (play.isPro) null else s(R.string.unavailable)
                Text(listOfNotNull(s(R.string.one_year), detail).joinToString(" · "),
                    modifier = Modifier.fillMaxWidth().testTag("plan-subtitle"),
                    fontSize = 12.sp, lineHeight = 18.sp, letterSpacing = 0.sp, color = Color(0xffdce0e6),
                    maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis)
            }
            if (play.isPro) Txt(s(R.string.active), 12, Color(0xff46d59f), true)
            if (!play.isPro && play.price == null) Box(Modifier.sizeIn(minWidth = 44.dp, minHeight = 44.dp)
                .clickable(role = Role.Button) { play.refreshEntitlements() }, contentAlignment = Alignment.Center) {
                Txt(s(R.string.retry), 13, Amber, true)
            }
            else Icon(Icons.Rounded.ChevronRight, null, tint = Color.White)
        }
        Panel {
            val device = LocalConfiguration.current.locales[0] ?: java.util.Locale.ENGLISH
            Setting(R.string.language, Icons.Rounded.Language,
                languages[state.language] ?: device.getDisplayName(device)) { choose = true }
            Setting(R.string.privacy, Icons.Rounded.PanTool, "bigpump.cc/privacy") { host.link(PRIVACY) }
        }
        Txt(s(R.string.defaults).uppercase(), 11, Slate, true, true)
        Panel {
            Setting(R.string.presets, Icons.Rounded.GridView, "Pro") { vm.gate { vm.go(Screen.PRESETS) } }
            Setting(R.string.paper, Icons.Rounded.Description, if (state.paper == Paper.A4) "A4" else s(R.string.letter)) {
                vm.change { it.copy(paper = if (it.paper == Paper.LETTER) Paper.A4 else Paper.LETTER) }
            }
        }
        Txt(s(R.string.subscription).uppercase(), 11, Slate, true, true)
        Panel {
            Setting(R.string.manage, Icons.Rounded.CreditCard) { host.link(MANAGE) }
            Setting(R.string.restore, Icons.Rounded.Refresh) { play.refreshEntitlements(true) }
            Setting(R.string.terms, Icons.Rounded.Description) { host.link(TERMS) }
        }
        SubscriptionMessage()
        Txt(s(R.string.renewal), 13, Slate)
        Panel { Setting(R.string.rate, Icons.Rounded.Star) { host.review() } }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Rounded.Lock, null, Modifier.size(14.dp), tint = Slate)
            Txt(s(R.string.local), 13, Slate, modifier = Modifier.padding(start = 6.dp))
        }
    }
}

@Composable fun Presets() {
    val state = data
    val vm = model
    var add by rememberSaveable { mutableIntStateOf(0) }
    if (add != 0) Ask(add, { add = 0 }) { name ->
        val room = add == R.string.room
        vm.gate {
            vm.change { if (room) it.copy(presetRooms = (it.presetRooms + name).distinct())
                else it.copy(presetTrades = (it.presetTrades + name).distinct()) }
        }
    }
    Sheet(R.string.presets) {
        for ((id, list) in listOf(R.string.room to state.presetRooms, R.string.trade to state.presetTrades)) {
            Chip("+ " + s(id)) { add = id }
            list.forEach { name ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Txt(name, modifier = Modifier.weight(1f))
                    Glyph(Icons.Rounded.DeleteOutline, R.string.remove) {
                        vm.gate {
                            vm.change { if (id == R.string.room) it.copy(presetRooms = it.presetRooms - name)
                                else it.copy(presetTrades = it.presetTrades - name) }
                        }
                    }
                }
            }
        }
    }
}

@Composable private fun Plans() {
    Panel {
        Column(Modifier.padding(9.dp)) {
            val rows = listOf(R.string.compare, R.string.active_jobs, R.string.unlimited_photos,
                R.string.clean_pdf, R.string.card, R.string.multi, R.string.delta, R.string.presets,
                R.string.queue, R.string.backup)
            rows.forEachIndexed { index, label ->
                Row(Modifier.heightIn(min = 28.dp).height(IntrinsicSize.Min), verticalAlignment = Alignment.CenterVertically) {
                    Txt(s(label), if (index == 0) 16 else 13, bold = index == 0, modifier = Modifier.weight(1f))
                    Box(Modifier.weight(.27f), contentAlignment = Alignment.Center) {
                        when (index) {
                            0 -> Txt(s(R.string.free), 14, Slate, true)
                            1 -> Txt("1", 14, bold = true)
                            in 2..4 -> Icon(Icons.Rounded.Check, s(R.string.included), Modifier.size(19.dp), Green)
                            else -> Icon(Icons.Rounded.Remove, s(R.string.not_included), Modifier.size(16.dp), Slate)
                        }
                    }
                    val edge = when (index) {
                        0 -> RoundedCornerShape(topStart = 10.dp, topEnd = 10.dp)
                        rows.lastIndex -> RoundedCornerShape(bottomStart = 10.dp, bottomEnd = 10.dp)
                        else -> RoundedCornerShape(0.dp)
                    }
                    Box(Modifier.weight(.34f).fillMaxHeight().background(Amber.copy(alpha = .14f), edge),
                        contentAlignment = Alignment.Center) {
                        when (index) {
                            0 -> Txt("Pro", 14, if (Ink == Graphite) Color(0xff885100) else Amber, true)
                            1 -> Txt(s(R.string.unlimited), 11, bold = true, center = true)
                            else -> Icon(Icons.Rounded.Check, s(R.string.included), Modifier.size(19.dp), Green)
                        }
                    }
                }
                if (index < rows.lastIndex) HorizontalDivider(thickness = .5.dp, color = Rule)
            }
        }
    }
}

@Composable private fun RowScope.PlanLink(id: Int, tag: String, external: Boolean = true, open: () -> Unit) {
    Row(Modifier.weight(1f).heightIn(min = 44.dp).testTag(tag).clickable(role = Role.Button, onClick = open),
        horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        Txt(s(id), 13, Steel, true, modifier = Modifier.weight(1f, false), center = true)
        if (external) Icon(Icons.Rounded.NorthEast, null, Modifier.padding(start = 4.dp).size(14.dp), tint = Steel)
    }
}

@Composable fun Paywall() {
    val host = LocalHost.current
    val vm = model
    val play = vm.play
    Column(Modifier.fillMaxSize().testTag("paywall-viewport").verticalScroll(rememberScrollState())) {
        Box(Modifier.fillMaxWidth().background(Navy)) {
            Canvas(Modifier.matchParentSize()) {
                val tint = Color.White.copy(alpha = .12f)
                val center = Offset(size.width * .79f, size.height / 2)
                for (i in -5..5) {
                    val dx = i * 20.dp.toPx()
                    drawLine(tint, Offset(center.x + dx, 0f), Offset(center.x + dx, size.height))
                    drawLine(tint, Offset(center.x - 100.dp.toPx(), center.y + dx), Offset(size.width, center.y + dx))
                }
                for (i in 5..7) drawCircle(tint, i * 12.dp.toPx(), center,
                    style = androidx.compose.ui.graphics.drawscope.Stroke(2f))
            }
            Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Txt(s(R.string.annual).uppercase(), 12, Amber, true, true)
                    Row {
                        Txt("RecheckLog", 23, Color.White, true)
                        Txt(" Pro", 23, Amber, true)
                    }
                    Txt(s(R.string.benefits), 15, Color(0xffdce0e6))
                }
                Image(painterResource(R.drawable.prism), null, Modifier.size(93.dp).clip(RoundedCornerShape(21.dp)))
                Spacer(Modifier.width(16.dp))
            }
            IconButton(onClick = { vm.pop() }, Modifier.align(Alignment.TopEnd)) {
                Icon(Icons.Rounded.Close, s(R.string.close), tint = Color.White)
            }
        }
        Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Plans()
            Txt(s(R.string.slot), 13, Slate, modifier = Modifier.fillMaxWidth(), center = true)
            val price = play.price
            val label = when {
                play.isPro -> if (price == null) s(R.string.active)
                    else s(R.string.active) + " · " + price + " / " + s(R.string.year)
                price == null -> s(R.string.unavailable) + " · " + s(R.string.retry)
                else -> s(R.string.subscribe) + " — " + price + " / " + s(R.string.year)
            }
            Action(label, Modifier.fillMaxWidth()) {
                if (play.isPro) host.link(MANAGE)
                else if (price == null) play.refreshEntitlements()
                else play.buy(host)
            }
            SubscriptionMessage()
            Txt(s(R.string.renewal), 13, Slate, modifier = Modifier.testTag("renewal"), center = true)
            Column {
                Row {
                    PlanLink(R.string.restore, "restore", external = false) { play.refreshEntitlements(true) }
                    PlanLink(R.string.manage, "manage") { host.link(MANAGE) }
                }
                Row {
                    PlanLink(R.string.privacy, "privacy") { host.link(PRIVACY) }
                    PlanLink(R.string.terms, "terms") { host.link(TERMS) }
                }
            }
        }
    }
}

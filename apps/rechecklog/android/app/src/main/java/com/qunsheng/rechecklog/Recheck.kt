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
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

@Composable fun Decisions(enabled: Boolean, choose: (Status) -> Unit) {
    Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(9.dp)) {
        Action(s(R.string.reopen), Modifier.weight(1f), Color(0xffd1342f), enabled, Icons.Rounded.Undo) { choose(Status.REOPENED) }
        Action(s(R.string.verify), Modifier.weight(1.42f), Color(0xff0f8159), enabled, Icons.Rounded.Check) { choose(Status.VERIFIED) }
    }
}

@Composable fun Comparator(original: Photo?, after: Photo?, first: Int, last: Int, side: Boolean) {
    var split by rememberSaveable { mutableFloatStateOf(.5f) }
    val locale = LocalConfiguration.current.locales[0] ?: java.util.Locale.ENGLISH
    val formatter = remember(locale) { DateTimeFormatter.ofPattern("MMM d", locale).withZone(ZoneOffset.UTC) }
    val desc = s(R.string.curtain)
    val backdrop = Rule
    Box(Modifier.fillMaxWidth().aspectRatio(1.16f).clip(RoundedCornerShape(16.dp)).background(backdrop)) {
        if (after == null) PhotoView(original, Modifier.fillMaxSize())
        else if (side) Row {
            PhotoView(original, Modifier.weight(1f).fillMaxHeight())
            Spacer(Modifier.width(3.dp))
            PhotoView(after, Modifier.weight(1f).fillMaxHeight())
        } else {
            PhotoView(original, Modifier.fillMaxSize())
            PhotoView(after, Modifier.fillMaxSize().drawWithContent {
                clipRect(left = size.width * split) {
                    drawRect(backdrop)
                    this@drawWithContent.drawContent()
                }
            })
            Canvas(Modifier.fillMaxSize().testTag("curtain").semantics {
                contentDescription = desc
                progressBarRangeInfo = ProgressBarRangeInfo(split, 0f..1f)
                setProgress { split = it.coerceIn(0f, 1f); true }
            }.pointerInput(Unit) {
                detectHorizontalDragGestures { change, _ ->
                    change.consume()
                    split = (change.position.x / size.width).coerceIn(0f, 1f)
                }
            }) {
                val x = size.width * split
                val mid = size.height / 2
                val r = 20.dp.toPx()
                drawLine(Color.White, Offset(x, 0f), Offset(x, size.height), 4.dp.toPx())
                drawLine(Amber, Offset(x, 0f), Offset(x, size.height), 2.dp.toPx())
                drawCircle(Color.White, r, Offset(x, mid))
                drawCircle(Amber, r - 2.dp.toPx(), Offset(x, mid))
                for (sign in listOf(-1, 1)) for (v in listOf(-1, 1)) {
                    drawLine(Graphite, Offset(x + sign * r * .45f, mid),
                        Offset(x + sign * r * .2f, mid + v * r * .25f), 2.dp.toPx())
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(10.dp), Arrangement.SpaceBetween) {
            listOf(first to original, last to after).forEach { (n, photo) ->
                val date = photo?.let { formatter.format(Instant.parse(it.time)) }.orEmpty()
                Txt(s(R.string.visit) + " $n  " + date, 11, Color.White, true, true,
                    Modifier.weight(1f, false).background(Navy, RoundedCornerShape(7.dp)).padding(8.dp))
            }
        }
    }
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
        listOf(R.string.original to original, R.string.follow to after).forEach { (label, photo) ->
            if (label == R.string.follow) VerticalDivider(Modifier.padding(vertical = 4.dp), color = Rule)
            Column(Modifier.weight(1f).padding(6.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.Lock, null, Modifier.size(14.dp), tint = Slate)
                    Txt(" " + s(label), 14, bold = true)
                }
                Txt(photo?.time?.substringAfter("T")?.take(8)?.plus(" UTC") ?: "—", 13, Slate, mono = true)
            }
        }
    }
}

@Composable fun Recheck() {
    val vm = model
    val state = data
    val job = state.job
    val pro = vm.play.isPro
    var side by rememberSaveable { mutableStateOf(false) }
    var trade by rememberSaveable { mutableStateOf(false) }
    var index by rememberSaveable { mutableIntStateOf(0) }
    var options by rememberSaveable { mutableStateOf(false) }
    val list = job.queue.groupBy { if (trade) it.trade else it.room }.values.flatten()
    val pos = index.coerceIn(0, list.lastIndex.coerceAtLeast(0))
    val issue = list.getOrNull(pos)
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Txt(s(R.string.recheck), 29, bold = true, modifier = Modifier.weight(1f, false))
            Box(Modifier.weight(.76f, false).heightIn(min = 44.dp).clickable { options = !options },
                contentAlignment = Alignment.Center) {
                Txt(s(if (pro) R.string.queue else R.string.preview), 11, Steel, true, center = true,
                    modifier = Modifier.padding(start = 6.dp).background(Steel.copy(alpha = .10f),
                        RoundedCornerShape(20.dp)).padding(horizontal = 8.dp, vertical = 5.dp))
            }
            Spacer(Modifier.weight(.01f))
            Glyph(Icons.Rounded.ChevronLeft, R.string.previous) { index = (pos - 1).coerceAtLeast(0) }
            Txt("${if (issue == null) 0 else pos + 1}/${list.size}", 14, bold = true, mono = true)
            Glyph(Icons.Rounded.ChevronRight, R.string.next) { index = minOf(list.lastIndex, pos + 1) }
        }
        HorizontalDivider(color = Rule)
        if (options || issue == null) {
            Strip {
                Chip(s(R.string.room), !trade) { trade = false; index = 0 }
                Chip(s(R.string.trade), trade) { trade = true; index = 0 }
                Chip(s(R.string.queue)) { vm.gate { vm.go(Screen.QUEUE) } }
            }
        }
        if (issue == null) { Txt(s(R.string.empty), 17, Slate); return@Column }
        key(issue.number) {
            var selection by rememberSaveable { mutableIntStateOf(0) }
            val first = issue.visits.first()
            val latest = issue.visits.lastOrNull { it != first && it.photos.isNotEmpty() }
            val original = first.photos.getOrNull(selection) ?: first.photos.firstOrNull()
            val follow = latest?.photos?.getOrNull(selection) ?: latest?.photos?.firstOrNull()
            val next = maxOf(job.round, issue.latest.number + 1)
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(11.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f).clickable { vm.item = issue.number; vm.go(Screen.DETAIL) }) {
                        Txt("${issue.tag}   ${issue.room}  /  ${issue.trade}", 14, Steel, true)
                        Txt(issue.title, 22, bold = true)
                    }
                    Surface(shape = RoundedCornerShape(9.dp)) {
                        Row {
                            repeat(2) { i ->
                                val chosen = (i == 1) == side
                                val label = s(if (i == 0) R.string.curtain else R.string.side)
                                IconButton(onClick = { side = i == 1 }, Modifier.size(44.dp).testTag("compare$i")
                                    .semantics { contentDescription = label; selected = chosen }
                                    .background(if (chosen) Ink else Color.Transparent, RoundedCornerShape(8.dp))) {
                                    PaneIcon(if (chosen) MaterialTheme.colorScheme.surface else Slate, curtain = i == 0)
                                }
                            }
                        }
                    }
                }
                if (state.canCompare(pro) || job.archived) {
                    Comparator(original, follow, first.number, latest?.number ?: next, side)
                    val count = maxOf(first.photos.size, latest?.photos?.size ?: 0)
                    if (count > 1) Strip { repeat(count) { i -> Chip((i + 1).toString(), i == selection) { selection = i } } }
                } else Action(s(R.string.multi), Modifier.fillMaxWidth()) { vm.go(Screen.PAYWALL) }
                Panel {
                    Column(Modifier.padding(14.dp)) {
                        Txt(s(R.string.visit) + " ${first.number}  ·  " + s(R.string.note), 12, Steel, true, true)
                        Txt(first.note.ifBlank { "—" }, modifier = Modifier.padding(top = 6.dp))
                    }
                }
                if (!job.archived) Chip(s(R.string.start) + " $next   + " + s(R.string.photo)) { vm.start(issue.number, true) }
            }
            if (!job.archived) Decisions(enabled = !vm.saving) { status ->
                if (status == Status.REOPENED) vm.start(issue.number, true)
                else vm.verify(issue.number)
            }
        }
    }
}

@Composable fun Queue() {
    val vm = model
    Sheet(R.string.queue) {
        data.active.forEach { job ->
            Txt(job.name, 19, bold = true)
            job.queue.forEach { issue ->
                Panel(Modifier.clickable {
                    vm.change({ vm.home(); vm.item = issue.number; vm.go(Screen.DETAIL) }) { it.select(job.id) }
                }) {
                    Txt("${issue.tag}  ${issue.title} · ${issue.room}", modifier = Modifier.padding(14.dp))
                }
            }
        }
    }
}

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
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.ui.geometry.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import kotlin.math.abs

@Composable fun Entry(label: Int, value: String, multiline: Boolean = false, update: (String) -> Unit) {
    OutlinedTextField(value, { update(it.take(if (multiline) 12000 else 160)) },
        Modifier.fillMaxWidth(), label = { Text(s(label)) }, minLines = if (multiline) 3 else 1,
        singleLine = !multiline, shape = RoundedCornerShape(12.dp))
}

@Composable fun Ask(label: Int, dismiss: () -> Unit, confirm: (String) -> Unit) {
    var value by rememberSaveable { mutableStateOf("") }
    AlertDialog(onDismissRequest = dismiss, text = { Entry(label, value) { value = it } },
        confirmButton = {
            TextButton(enabled = value.isNotBlank(), onClick = { confirm(value.trim()); dismiss() }) { Text(s(R.string.save)) }
        }, dismissButton = { TextButton(onClick = dismiss) { Text(s(R.string.cancel)) } })
}

@Composable private fun defaultTrades() = listOf(s(R.string.electrical), s(R.string.plumbing),
    s(R.string.drywall), s(R.string.paint), s(R.string.hvac), s(R.string.flooring))

@Composable fun Jobs() {
    val vm = model
    val state = data
    val pro = vm.play.isPro
    var name by rememberSaveable { mutableStateOf("") }
    var client by rememberSaveable { mutableStateOf("") }
    var address by rememberSaveable { mutableStateOf("") }
    val defaults = defaultTrades()
    Sheet(R.string.jobs) {
        state.jobs.forEach { job ->
            Panel {
                Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f).clickable { vm.change({ vm.home() }) { it.select(job.id) } }) {
                        Txt(job.name, 17, bold = true)
                        Txt((if (job.sample) s(R.string.sample) else if (job.archived) s(R.string.archived) else s(R.string.active)) +
                            "   ·   ${job.queue.size} " + s(R.string.open), 13, Slate)
                    }
                    if (!job.sample) TextButton(onClick = {
                        vm.gate(!job.archived || state.canStart(pro)) {
                            vm.change { if (job.archived) it.activate(job.id, pro) else it.update(job.copy(archived = true)) }
                        }
                    }) { Text(s(if (job.archived) R.string.activate else R.string.archive)) }
                    Glyph(Icons.Rounded.ChevronRight, R.string.choose) { vm.change({ vm.home() }) { it.select(job.id) } }
                }
            }
        }
        Txt(s(R.string.new_job), 22, bold = true)
        Entry(R.string.job_name, name) { name = it }
        Entry(R.string.client, client) { client = it }
        Entry(R.string.address, address) { address = it }
        if (name.isNotBlank()) Action(s(R.string.new_job), Modifier.fillMaxWidth()) {
            vm.gate(state.canStart(pro)) {
                val job = Job(name.trim(), client, address,
                    rooms = if (pro) state.presetRooms else emptyList(),
                    trades = (defaults + if (pro) state.presetTrades else emptyList()).distinct())
                vm.change({ vm.home() }) { it.add(job, pro) }
            }
        }
        Txt(s(R.string.slot), 14, Slate)
        TextButton(onClick = { vm.gate { vm.go(Screen.BACKUP) } }) { Text(s(R.string.backup)) }
    }
}

@Composable fun StatusBar(items: List<Issue>, gauge: Boolean = false) {
    val colors = listOf(Green, Red, Signal)
    val counts = listOf(Status.VERIFIED, Status.REOPENED, Status.OPEN).map { status ->
        items.count { it.latest.status == status }
    }
    val rule = Rule
    Canvas(Modifier.fillMaxWidth().height(if (gauge) 34.dp else 10.dp)) {
        val n = items.size.coerceAtLeast(1)
        val unit = size.width / n
        val h = if (gauge) 22.dp.toPx() else size.height
        if (items.isEmpty()) drawRoundRect(rule, size = Size(size.width, h), cornerRadius = CornerRadius(5f))
        var index = 0
        counts.forEachIndexed { i, count ->
            val segmented = gauge && n <= 60
            repeat(if (segmented) count else if (count > 0) 1 else 0) {
                val step = if (segmented) 1 else count
                val width = unit * step
                drawRoundRect(colors[i], Offset(index * unit, 0f), Size(width - minOf(width / 6, 1.6.dp.toPx()), h),
                    CornerRadius(3.dp.toPx()))
                index += step
            }
        }
        if (gauge) {
            val ticks = minOf(n * 2, 60)
            for (i in 0..ticks) {
                val x = size.width * i / ticks
                drawLine(rule, Offset(x, h + 3.dp.toPx()), Offset(x, h + (if (i % 2 == 0) 11 else 7).dp.toPx()), 1.dp.toPx())
            }
        }
    }
}

@Composable fun DotLabel(label: String, color: Color, modifier: Modifier = Modifier, textColor: Color = Ink) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(8.dp).background(color, RoundedCornerShape(4.dp)))
        Spacer(Modifier.width(5.dp))
        Txt(label, 13, textColor, bold = true)
    }
}

@Composable fun Gauge(job: Job) {
    val items = job.issues
    Panel {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row {
                Txt(s(R.string.closure).uppercase(), 11, Slate, true, true, Modifier.weight(1f))
                Txt(s(R.string.visit).uppercase() + " " + job.round.toString().padStart(2, '0'), 11, Steel, true, true)
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Txt(items.count { it.verified }.toString(), 39, bold = true, mono = true)
                Txt("/${items.size}", 22, Slate, mono = true)
                Spacer(Modifier.width(7.dp))
                DotLabel(s(R.string.verified), Green, Modifier.weight(1f), textColor = Green)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    DotLabel("${items.count { it.latest.status == Status.REOPENED }} " + s(R.string.reopened), Red)
                    DotLabel("${items.count { it.latest.status == Status.OPEN }} " + s(R.string.open), Signal)
                }
            }
            StatusBar(items, true)
        }
    }
}

@Composable fun Thumb(photo: Photo?, modifier: Modifier, contentScale: ContentScale = ContentScale.Fit) {
    val store = model.store
    val job = data.job
    val image by produceState<android.graphics.Bitmap?>(null, photo?.id, job.id) {
        if (photo != null) value = withContext(Dispatchers.IO) { runCatching { store.thumb(job, photo) }.getOrNull() }
    }
    Box(modifier.clip(RoundedCornerShape(11.dp)).background(Rule), contentAlignment = Alignment.Center) {
        image?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = contentScale) }
            ?: Icon(Icons.Rounded.PhotoCamera, s(R.string.photo), tint = Slate)
    }
}

@Composable private fun DefectRow(issue: Issue) {
    val vm = model
    val status = issue.latest.status
    val color = when (status) { Status.VERIFIED -> Green; Status.OPEN -> Signal; Status.REOPENED -> Red }
    var quick by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().clickable { vm.item = issue.number; vm.go(Screen.DETAIL) }
        .pointerInput(issue) {
            var dx = 0f
            detectHorizontalDragGestures(onDragStart = { dx = 0f },
                onDragEnd = { if (abs(dx) > 48.dp.toPx()) quick = !quick }) { _, delta -> dx += delta }
        }.padding(horizontal = 11.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Box {
            Thumb(issue.evidence.firstOrNull(), Modifier.size(70.dp), contentScale = ContentScale.Crop)
            Box(Modifier.align(Alignment.BottomStart).padding(3.dp).background(Navy, RoundedCornerShape(5.dp)).padding(4.dp, 2.dp)) {
                Txt(issue.tag, 11, Color.White, true, true)
            }
        }
        Column(Modifier.padding(start = 12.dp).weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Txt(issue.title, 17, bold = true)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Txt(issue.trade, 12, Steel, true, modifier = Modifier.weight(1f, false)
                    .background(Steel.copy(alpha = .1f), RoundedCornerShape(5.dp)).padding(6.dp, 2.dp))
                Txt(issue.room, 13, Slate, modifier = Modifier.weight(1f).padding(start = 7.dp))
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(8.dp).background(color, RoundedCornerShape(4.dp)))
                Txt("V${issue.statusVisit.number}", 12, Slate, true, true, Modifier.padding(horizontal = 6.dp))
                val labelColor = if (status == Status.OPEN && Ink == Graphite) Color(0xff925500) else color
                Txt(s(status.label), 13, labelColor, true)
            }
        }
        Icon(Icons.Rounded.ChevronRight, null, tint = Slate)
    }
    if (quick && !data.job.archived) BasicActions(issue)
}

@Composable fun BasicActions(issue: Issue) {
    val vm = model
    val state = data
    Row(Modifier.fillMaxWidth(), Arrangement.SpaceEvenly) {
        TextButton(onClick = {
            vm.gate(state.writable(vm.play.isPro)) {
                vm.change({ vm.home() }) {
                    it.update(it.job.basic(issue.number, if (issue.verified) Status.REOPENED else Status.VERIFIED))
                }
            }
        }) { Text(s(if (issue.verified) R.string.reopen else R.string.verify)) }
        if (!issue.verified) TextButton(onClick = { vm.start(issue.number, true) }) { Text(s(R.string.proof)) }
    }
}

@Composable fun Walk() {
    val vm = model
    val state = data
    val job = state.job
    val pro = vm.play.isPro
    val defaults = defaultTrades()
    var room by rememberSaveable(job.id, data.language) { mutableStateOf("") }
    var add by rememberSaveable { mutableStateOf(false) }
    var expanded by rememberSaveable { mutableStateOf(false) }
    val all = job.issues.filter { room.isEmpty() || it.room == room }
    val open = all.filterNot { it.verified }
    val done = all.filter { it.verified }
    if (add) Ask(R.string.room, { add = false }) { name ->
        vm.change({ room = name }) { it.update(it.job.copy(rooms = (it.job.rooms + name).distinct(), lastRoom = name)) }
    }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
                Surface(onClick = { vm.go(Screen.JOBS) }, shape = RoundedCornerShape(22.dp), shadowElevation = 1.dp) {
                    Row(Modifier.heightIn(min = 44.dp).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                        Txt(job.name, 17, bold = true, modifier = Modifier.weight(1f, false))
                        Icon(Icons.Rounded.ExpandMore, s(R.string.jobs))
                    }
                }
            }
            Glyph(Icons.Rounded.IosShare, R.string.card) { vm.go(Screen.CARD) }
            Glyph(Icons.Rounded.Settings, R.string.settings) { vm.go(Screen.SETTINGS) }
        }
        val rows = if (expanded) open + done else open
        val filters: @Composable () -> Unit = {
            Gauge(job)
            Box(Modifier.padding(vertical = 6.dp)) {
                Strip {
                    Chip(s(R.string.all), room == "") { room = "" }
                    job.rooms.forEach { name -> Chip(name, room == name) { room = name } }
                    if (!job.archived) {
                        val editable = data.writable(vm.play.isPro)
                        Chip("+ " + s(R.string.room)) {
                            if (job.sample) vm.go(Screen.JOBS) else vm.gate(editable) { add = true }
                        }
                    }
                }
            }
        }
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(bottom = 6.dp)) {
            // Scroll the gauge with the list on short screens or at large font scales.
            val compact = maxHeight < 380.dp || LocalDensity.current.fontScale > 1.3f
            Column {
                if (!compact) filters()
                if (compact || rows.isNotEmpty() || all.isEmpty()) Panel {
                    LazyColumn(Modifier.fillMaxWidth()) {
                        if (compact) item(key = "filters") { Column { filters() } }
                        if (all.isEmpty()) item { Txt(s(R.string.empty), 16, Slate, modifier = Modifier.padding(18.dp)) }
                        itemsIndexed(rows, key = { _, issue -> issue.number }) { index, issue ->
                            DefectRow(issue)
                            if (index < rows.lastIndex) {
                                HorizontalDivider(Modifier.padding(start = 93.dp), thickness = .5.dp, color = Rule)
                            }
                        }
                    }
                }
            }
        }
        Row(Modifier.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f).clickable { expanded = !expanded }.heightIn(min = 48.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.CheckCircle, null, tint = Green)
                Txt(" ${done.size} " + s(R.string.verified), 14, Slate, modifier = Modifier.weight(1f, false))
                Icon(if (expanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, null)
            }
            if (!job.archived) {
                ExtendedFloatingActionButton(onClick = {
                    when {
                        !job.sample -> vm.start(room = room)
                        state.active.isNotEmpty() -> vm.go(Screen.JOBS)
                        else -> {
                            val next = Job("", rooms = if (pro) state.presetRooms else emptyList(),
                                trades = (defaults + if (pro) state.presetTrades else emptyList()).distinct())
                            vm.change({ vm.go(Screen.EDIT) }) { it.firstCapture(next, pro) }
                        }
                    }
                }, containerColor = Amber,
                    contentColor = Graphite, shape = RoundedCornerShape(30.dp)) {
                    Icon(Icons.Rounded.Add, null, Modifier.size(22.dp))
                    Text(s(R.string.log), Modifier.padding(start = 6.dp).width(IntrinsicSize.Max).testTag("log-label"),
                        fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Graphite,
                        maxLines = 1, softWrap = false)
                }
            }
        }
    }
}

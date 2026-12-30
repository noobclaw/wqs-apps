package com.qunsheng.rechecklog

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import android.graphics.Bitmap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.ContentScale
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

@Composable fun Matrix(job: Job) {
    Panel {
        Column(Modifier.padding(15.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row {
                Txt(s(R.string.matrix), 16, bold = true, modifier = Modifier.weight(1f))
                Txt("${job.issues.count { it.verified }}/${job.issues.size}", 14, Steel, true, true)
            }
            job.issues.groupBy { it.trade }.forEach { (trade, items) ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Txt(trade, 14, modifier = Modifier.weight(1f))
                    Box(Modifier.weight(2f).padding(horizontal = 8.dp)) { StatusBar(items) }
                    Txt("${items.count { it.verified }}/${items.size}", 13, bold = true, mono = true)
                }
            }
            Row(Modifier.padding(top = 4.dp)) {
                DotLabel(s(R.string.verified), Green, Modifier.weight(1f))
                DotLabel(s(R.string.reopened), Red, Modifier.weight(1f))
                DotLabel(s(R.string.open), Signal, Modifier.weight(.76f))
            }
        }
    }
}

private val exporting = Mutex()

@Composable private fun PageArrow(previous: Boolean, enabled: Boolean, onClick: () -> Unit) {
    IconButton(onClick = onClick, enabled = enabled) {
        Surface(Modifier.size(36.dp), shape = CircleShape, color = Color.White,
            shadowElevation = if (enabled) 1.dp else 0.dp) {
            Box(contentAlignment = Alignment.Center) {
                Icon(if (previous) Icons.Rounded.ChevronLeft else Icons.Rounded.ChevronRight,
                    s(if (previous) R.string.previous else R.string.next),
                    tint = if (enabled) Color(0xff244b7a) else Color(0xffacb5c0))
            }
        }
    }
}

@Composable fun Handover() {
    val vm = model
    val state = data
    val host = LocalHost.current
    val job = state.job
    val context = LocalContext.current
    val reports = remember(context) { Reports(context, vm.store) }
    var paper by rememberSaveable { mutableStateOf(state.paper) }
    var delta by rememberSaveable { mutableStateOf(false) }
    var trade by rememberSaveable { mutableStateOf(job.issues.firstOrNull()?.trade.orEmpty()) }
    var since by rememberSaveable { mutableIntStateOf((job.round - 1).coerceAtLeast(1)) }
    val scope = if (delta && vm.play.isPro) Scope(trade, since) else null
    var retry by remember { mutableIntStateOf(0) }
    var index by remember(job, scope, paper) { mutableIntStateOf(0) }
    var file by remember(job, scope, paper, context, retry) { mutableStateOf<File?>(null) }
    var page by remember(job, scope, paper, context, index, retry) { mutableStateOf<ReportPage?>(null) }
    var failed by remember(job, scope, paper, context, retry) { mutableStateOf(false) }
    LaunchedEffect(job, scope, paper, context, retry, index) {
        try {
            val existing = file
            val result = withContext(Dispatchers.IO) {
                exporting.withLock {
                    val output = existing ?: reports.pdf(job, paper, scope)
                    output to render(output, index)
                }
            }
            file = result.first
            page = result.second
        } catch (e: CancellationException) { throw e }
        catch (_: Exception) { failed = true }
    }
    val dots = Slate.copy(alpha = .22f)
    Column(Modifier.fillMaxSize().testTag("handover-viewport").verticalScroll(rememberScrollState()).padding(bottom = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Txt(s(R.string.handover), 30, bold = true, modifier = Modifier.weight(1f))
            Glyph(Icons.Rounded.Inventory2, R.string.backup) { vm.gate { vm.go(Screen.BACKUP) } }
        }
        Matrix(job)
        Segments(listOf(s(R.string.full) + " · " + s(R.string.free), s(R.string.delta) + " · Pro"),
            if (scope == null) 0 else 1) { i -> vm.gate(i == 0 || vm.play.isPro) { delta = i == 1 } }
        if (scope != null) {
            Strip { job.issues.map { it.trade }.distinct().forEach { t -> Chip(t, trade == t) { trade = t } } }
            Strip {
                Txt(s(R.string.since))
                for (v in 1..maxOf(1, job.round - 1)) Chip("V$v", v == since) { since = v }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Txt(s(R.string.pdf_preview), 16, bold = true, modifier = Modifier.weight(1f))
            Segments(listOf(s(R.string.letter), "A4"), paper.ordinal, Modifier.weight(1.12f)) { paper = Paper.entries[it] }
        }
        Box(Modifier.fillMaxWidth().height(228.dp).clip(RoundedCornerShape(14.dp)).background(Rule.copy(alpha = .7f)),
            contentAlignment = Alignment.Center) {
            Canvas(Modifier.fillMaxSize()) {
                val step = 12.dp.toPx()
                for (x in 1..(size.width / step).toInt()) for (y in 1..(size.height / step).toInt())
                    drawCircle(dots, .8.dp.toPx(), Offset(x * step, y * step))
            }
            val current = page
            if (current != null) {
                Surface(Modifier.padding(vertical = 9.dp).fillMaxHeight()
                    .aspectRatio(current.image.width.toFloat() / current.image.height, matchHeightConstraintsFirst = true),
                    color = Color.White, shadowElevation = 4.dp) {
                    Image(current.image.asImageBitmap(), s(R.string.pdf_preview),
                        Modifier.fillMaxSize().testTag("pdf"), contentScale = ContentScale.Fit)
                }
                Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), Arrangement.SpaceBetween) {
                    PageArrow(previous = true, enabled = index > 0) { index = (index - 1).coerceAtLeast(0) }
                    PageArrow(previous = false, enabled = index + 1 < current.count) {
                        index = (index + 1).coerceAtMost(current.count - 1)
                    }
                }
            } else if (failed) Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Txt(s(R.string.failed), 14)
                Chip(s(R.string.retry)) { retry++ }
            } else CircularProgressIndicator()
        }
        file?.let { pdf ->
            if (page != null) Action(s(R.string.share_pdf), Modifier.fillMaxWidth().testTag("share-pdf"),
                icon = Icons.Rounded.IosShare) { host.send(pdf, "application/pdf") }
        }
        Row(Modifier.fillMaxWidth().testTag("progress-card").clickable { vm.go(Screen.CARD) }.heightIn(min = 44.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Rounded.PhotoLibrary, null, tint = Steel)
            Txt(s(R.string.card), 14, Steel, true, modifier = Modifier.weight(1f).padding(horizontal = 7.dp))
            Txt("1080×1350  ", 11, Slate, true, true)
            Txt(s(R.string.free), 12, Green, true, modifier = Modifier
                .background(Green.copy(alpha = .1f), CircleShape).padding(horizontal = 8.dp, vertical = 3.dp))
        }
    }
}

@Composable fun ShareCard() {
    val host = LocalHost.current
    val vm = model
    val job = data.job
    val context = LocalContext.current
    var hide by rememberSaveable(job.id) { mutableStateOf(true) }
    val scope = rememberCoroutineScope()
    // Drop the previous image immediately on a privacy change, before the next render.
    val masked = hide
    var image by remember(job, masked, context) { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(job, masked, context) {
        image = withContext(Dispatchers.Default) { Reports(context, vm.store).card(job, masked) }
    }
    val rendered = image
    Sheet(R.string.card) {
        Box(Modifier.fillMaxWidth().aspectRatio(1080f / 1350f).clip(RoundedCornerShape(14.dp)),
            contentAlignment = Alignment.Center) {
            if (rendered == null) CircularProgressIndicator()
            else Image(rendered.asImageBitmap(), s(R.string.card), Modifier.fillMaxSize().testTag("share-preview"))
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Txt(s(R.string.hide), modifier = Modifier.weight(1f))
            Switch(hide, { hide = it })
        }
        Action(s(R.string.share_png) + "  ·  1080×1350", Modifier.fillMaxWidth(),
            enabled = rendered != null, icon = Icons.Rounded.IosShare) {
            if (rendered == null || masked != hide) return@Action
            scope.launch {
                try {
                    val file = File(host.cacheDir, "share/${job.id}-$masked.png")
                    withContext(Dispatchers.IO) { atomic(file) { check(rendered.compress(Bitmap.CompressFormat.PNG, 100, it)) } }
                    if (masked == hide) host.send(file, "image/png")
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) { vm.error = R.string.failed }
            }
        }
    }
}

@Composable fun Backup() {
    val host = LocalHost.current
    val vm = model
    val job = vm.ledger?.job ?: return
    val scope = rememberCoroutineScope()
    var saved by remember { mutableStateOf(false) }
    val write = rememberLauncherForActivityResult(CreateDocument("application/zip")) { uri ->
        if (uri != null) vm.gate {
            scope.launch {
                try {
                    withContext(Dispatchers.IO) {
                        val tmp = File.createTempFile("archive", ".zip", host.cacheDir)
                        try {
                            vm.store.backup(job, tmp.outputStream())
                            requireNotNull(host.contentResolver.openOutputStream(uri)).use { out ->
                                tmp.inputStream().use { it.copyTo(out) }
                            }
                        } finally { tmp.delete() }
                    }
                    saved = true
                } catch (_: Exception) { vm.error = R.string.failed }
            }
        }
    }
    val read = rememberLauncherForActivityResult(OpenDocument()) { uri ->
        if (uri != null) vm.gate {
            vm.change({ vm.tab = 0; vm.home() }) {
                val copy = requireNotNull(host.contentResolver.openInputStream(uri)).use(vm.store::restore)
                it.add(copy, true)
            }
        }
    }
    Sheet(R.string.backup) {
        Txt(job.name, 22, bold = true)
        Txt(s(R.string.local), 14, Slate)
        Action(s(R.string.export_zip), Modifier.fillMaxWidth()) {
            vm.gate { host.external { write.launch("RecheckLog-${job.id}.zip") } }
        }
        Action(s(R.string.restore_zip), Modifier.fillMaxWidth(), Steel) {
            vm.gate { host.external { read.launch(arrayOf("application/zip", "application/octet-stream")) } }
        }
        if (saved) Txt(s(R.string.saved), color = Green)
    }
}

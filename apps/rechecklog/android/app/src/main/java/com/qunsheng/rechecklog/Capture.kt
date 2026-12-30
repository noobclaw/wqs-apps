package com.qunsheng.rechecklog

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import android.Manifest
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput

@Composable fun PhotoView(photo: Photo?, modifier: Modifier, tap: ((Float, Float) -> Unit)? = null) {
    val store = model.store
    val job = data.job
    val image = key(job.id, photo?.id) {
        produceState<android.graphics.Bitmap?>(null) {
            if (photo != null) value = withContext(Dispatchers.IO) {
                runCatching { decode(store.file(job, photo), 1280) }.getOrNull()
            }
        }
    }.value
    if (image == null || photo == null) {
        Box(modifier.background(Rule), contentAlignment = Alignment.Center) { Icon(Icons.Rounded.AddAPhoto, s(R.string.photo)) }
        return
    }
    val gesture = if (tap == null) Modifier else Modifier.pointerInput(photo, tap) {
        detectTapGestures { p ->
            val box = aspectFit(image.width, image.height, android.graphics.RectF(0f, 0f, size.width.toFloat(), size.height.toFloat()))
            if (box.contains(p.x, p.y)) tap((p.x - box.left) / box.width(), (p.y - box.top) / box.height())
        }
    }
    Canvas(modifier.then(gesture)) {
        val rect = aspectFit(image.width, image.height, android.graphics.RectF(0f, 0f, size.width, size.height))
        drawContext.canvas.nativeCanvas.apply {
            drawBitmap(image, null, rect, android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG))
            drawMarks(rect, photo.marks)
        }
    }
}

@Composable private fun CaptureActions(d: Draft) {
    val host = LocalHost.current
    val vm = model
    var denied by rememberSaveable { mutableStateOf(false) }
    val picker = rememberLauncherForActivityResult(OpenMultipleDocuments()) { vm.importPhotos(it) }
    val camera = rememberLauncherForActivityResult(TakePicture()) { vm.photoResult(it) }
    val permission = rememberLauncherForActivityResult(RequestPermission()) { granted ->
        denied = !granted
        val pending = vm.ledger?.draft?.pending
        if (granted && pending != null) {
            try { camera.launch(host.uriFor(vm.store.capture(pending))) }
            catch (_: Exception) { denied = true; vm.photoResult(false) }
        } else vm.photoResult(false)
    }
    val pending = d.pending
    if (pending != null) {
        Txt(s(R.string.recover), 14)
        Row {
            TextButton(onClick = { vm.photoResult(true) }) { Text(s(R.string.recover)) }
            TextButton(onClick = { vm.photoResult(false) }) { Text(s(R.string.cancel)) }
        }
    } else if (d.photos.size < 8) {
        Strip {
            Chip(s(R.string.camera)) {
                vm.change({ host.external { permission.launch(Manifest.permission.CAMERA) } }) {
                    it.copy(draft = requireNotNull(it.draft).copy(pending = Photo()))
                }
            }
            Chip(s(R.string.files)) {
                vm.change({ host.external { picker.launch(arrayOf("image/*")) } }) { it }
            }
            Txt("${d.photos.size}/8", 14, Steel, true, true)
        }
    }
    if (denied) {
        Txt(s(R.string.denied), 14, Red)
        TextButton(onClick = {
            host.external {
                host.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${host.packageName}")))
            }
        }) { Text(s(R.string.open_settings)) }
    }
}

@Composable fun Editor(d: Draft) {
    val vm = model
    // Editable preset values must come from the journal, including in the sample job.
    val job = vm.ledger?.job ?: return
    val displayedIssue = if (d.followUp) data.job.issues.first { it.number == d.number } else null
    var title by rememberSaveable { mutableStateOf(d.title) }
    var note by rememberSaveable { mutableStateOf(d.note) }
    var choice by rememberSaveable { mutableIntStateOf(0) }
    var index by rememberSaveable { mutableIntStateOf(0) }
    var tool by rememberSaveable { mutableIntStateOf(0) }
    var discard by rememberSaveable { mutableStateOf(false) }
    BackHandler { discard = true }
    if (discard) AlertDialog(onDismissRequest = { discard = false },
        title = { Text(s(R.string.discard)) },
        confirmButton = { TextButton(onClick = { vm.change({ vm.home() }) { it.discard() } }) { Text(s(R.string.discard)) } },
        dismissButton = { TextButton(onClick = { discard = false }) { Text(s(R.string.cancel)) } })
    if (choice != 0) Ask(choice, { choice = 0 }) { name ->
        val room = choice == R.string.room
        vm.draft { if (room) it.copy(room = name) else it.copy(trade = name) }
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Txt(s(if (d.followUp) R.string.proof else R.string.log), 24, bold = true, modifier = Modifier.weight(1f))
            Glyph(Icons.Rounded.Close, R.string.cancel) { discard = true }
        }
        if (d.newJob) {
            var name by rememberSaveable { mutableStateOf(job.name) }
            var client by rememberSaveable { mutableStateOf(job.client) }
            var address by rememberSaveable { mutableStateOf(job.address) }
            Entry(R.string.job_name, name) { value ->
                name = value
                vm.text { it.update(it.job.copy(name = value)) }
            }
            Entry(R.string.client, client) { value ->
                client = value
                vm.text { it.update(it.job.copy(client = value)) }
            }
            Entry(R.string.address, address) { value ->
                address = value
                vm.text { it.update(it.job.copy(address = value)) }
            }
        }
        if (!d.followUp) {
            Entry(R.string.title, title) { v -> title = v; vm.draftText { it.copy(title = v) } }
            for ((id, options) in listOf(R.string.room to job.rooms, R.string.trade to job.trades)) {
                val room = id == R.string.room
                val selected = if (room) d.room else d.trade
                Strip {
                    Chip("+ " + s(id)) { choice = id }
                    (listOf(selected) + options).distinct().filter { it.isNotBlank() }.forEach { v ->
                        Chip(v, selected == v) { vm.draft { if (room) it.copy(room = v) else it.copy(trade = v) } }
                    }
                }
            }
        } else if (displayedIssue != null) {
            Txt(displayedIssue.title, 19, bold = true)
            Txt("${displayedIssue.room}  /  ${displayedIssue.trade}", 15, Steel)
        }
        Entry(R.string.note, note, true) { v -> note = v; vm.draftText { it.copy(note = v) } }
        CaptureActions(d)
        if (d.photos.isNotEmpty()) {
            if (d.followUp) {
                val issue = job.issues.first { it.number == d.number }
                var side by rememberSaveable { mutableStateOf(false) }
                Segments(listOf(s(R.string.curtain), s(R.string.side)), if (side) 1 else 0) { side = it == 1 }
                Comparator(issue.visits.first().photos.firstOrNull(), d.photos.getOrNull(index),
                    issue.visits.first().number, maxOf(issue.latest.number + 1, job.round), side)
            }
            Strip {
                d.photos.forEachIndexed { i, p ->
                    Thumb(p, Modifier.size(66.dp).border(2.dp, if (i == index) Amber else Rule,
                        RoundedCornerShape(11.dp)).clickable { index = i })
                }
            }
            val photo = d.photos.getOrElse(index) { d.photos.last() }
            fun marks(edit: (List<Mark>) -> List<Mark>) = vm.draft { old ->
                old.copy(photos = old.photos.map { if (it.id == photo.id) it.copy(marks = edit(it.marks)) else it })
            }
            Strip {
                listOf(R.string.pin, R.string.arrow, R.string.circle).forEachIndexed { i, id ->
                    Chip(s(id), tool == i) { tool = i }
                }
                Glyph(Icons.Rounded.Undo, R.string.undo) { marks { it.dropLast(1) } }
                Glyph(Icons.Rounded.DeleteOutline, R.string.remove) {
                    index = 0
                    vm.draft { old -> old.copy(photos = old.photos.filterNot { it.id == photo.id }) }
                }
            }
            Txt(s(R.string.tap), 13, Slate)
            PhotoView(photo, Modifier.fillMaxWidth().height(265.dp).background(Rule)) { x, y ->
                marks { it + Mark(Tool.entries[tool], x, y) }
            }
        }
        val canSave = !vm.saving && d.pending == null && job.name.isNotBlank() &&
            title.isNotBlank() && d.room.isNotBlank() && d.trade.isNotBlank()
        if (d.followUp) Decisions(enabled = canSave) { vm.save(it) }
        else Action(s(R.string.save), Modifier.fillMaxWidth(), enabled = canSave) { vm.save(Status.OPEN) }
    }
}

@Composable fun Detail() {
    val vm = model
    val job = data.job
    val issue = job.issues.find { it.number == vm.item } ?: return
    Column(Modifier.fillMaxSize().padding(horizontal = 16.dp)) {
        Heading(R.string.history)
        LazyColumn(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            item {
                Txt("${issue.tag}   ${issue.title}", 22, bold = true)
                Txt("${issue.room}  /  ${issue.trade}", 15, Steel)
                if (!job.archived) {
                    if (issue.visits.size == 1 && issue.latest.number == job.round) {
                        Chip(s(R.string.edit)) { vm.start(issue.number) }
                    }
                    BasicActions(issue)
                }
            }
            issue.visits.forEach { visit ->
                item {
                    Panel {
                        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Txt(s(R.string.visit) + " ${visit.number}   ·   " + s(visit.status.label), 16, bold = true)
                            Txt(visit.time, 12, Slate, mono = true)
                            if (visit.note.isNotEmpty()) Txt(visit.note)
                        }
                    }
                }
                items(visit.photos, key = { it.id }) { photo ->
                    PhotoView(photo, Modifier.fillMaxWidth().height(235.dp))
                    Txt(photo.time, 12, Slate, mono = true)
                }
            }
        }
    }
}

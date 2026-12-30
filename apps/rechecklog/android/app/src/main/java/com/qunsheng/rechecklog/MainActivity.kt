package com.qunsheng.rechecklog

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job as CoroutineJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import android.app.Application
import android.content.*
import android.content.res.Configuration
import android.os.Bundle
import android.net.Uri
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.core.content.FileProvider
import androidx.compose.ui.platform.LocalConfiguration
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.google.android.play.core.review.ReviewManagerFactory
import java.io.File
import java.util.Locale
import kotlinx.coroutines.channels.Channel

class MainActivity : ComponentActivity() {
    val vm by viewModels<FieldModel>()
    val play get() = vm.play
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent { FieldApp(this) }
    }

    override fun onResume() {
        super.onResume()
        play.refreshEntitlements()
    }

    override fun onPause() {
        vm.flush()
        super.onPause()
    }

    fun uriFor(file: File) = FileProvider.getUriForFile(this, "$packageName.files", file)

    fun send(file: File, mime: String) {
        val uri = uriFor(file)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mime
            clipData = ClipData.newUri(contentResolver, file.name, uri)
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        external { startActivity(Intent.createChooser(intent, null)) }
    }

    fun link(url: String) = external { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
    fun external(action: () -> Unit) {
        try { action() } catch (_: Exception) { vm.error = R.string.failed }
    }

    fun review() {
        val manager = ReviewManagerFactory.create(this)
        manager.requestReviewFlow().addOnCompleteListener(this) { request ->
            if (request.isSuccessful) manager.launchReviewFlow(this, request.result)
            else link("https://play.google.com/store/apps/details?id=$packageName")
        }
    }
}

enum class Screen { HOME, JOBS, EDIT, DETAIL, SETTINGS, PAYWALL, CARD, BACKUP, PRESETS, QUEUE }

class FieldModel(app: Application) : AndroidViewModel(app) {
    val play = PlayStore(app)
    val store = Store(app.filesDir)
    var ledger by mutableStateOf<Ledger?>(null)
        private set
    var tab by mutableIntStateOf(0)
    var item by mutableIntStateOf(0)
    var error by mutableIntStateOf(0)
    var screen by mutableStateOf(Screen.HOME)
    var forceDark by mutableStateOf<Boolean?>(null)
    private val stack = mutableListOf<Screen>()
    private val operations = Channel<suspend () -> Unit>(Channel.UNLIMITED)
    private var pendingWrite: CoroutineJob? = null
    private var dirty = false
    private var cleared = false
    var saving by mutableStateOf(false)
        private set

    init {
        // Drain accepted writes even if onCleared follows onPause immediately.
        // Closing the channel terminates this worker after the final flush.
        CoroutineScope(Dispatchers.Main.immediate).launch {
            for (action in operations) {
                try { action() }
                catch (_: Exception) { error = R.string.failed }
            }
        }
        open()
    }

    fun open() {
        operations.trySend {
            ledger = withContext(Dispatchers.IO) { store.open(getApplication()) }
            if (ledger?.draft != null) screen = Screen.EDIT
        }
    }

    fun go(next: Screen) {
        if (screen == next) return
        stack.add(screen)
        screen = next
    }
    fun pop() { screen = stack.removeLastOrNull() ?: Screen.HOME }
    fun home() { stack.clear(); screen = Screen.HOME }
    fun gate(allowed: Boolean = play.isPro, action: () -> Unit) {
        if (allowed) action() else go(Screen.PAYWALL)
    }

    // Every edit runs in queue order. Only text can wait for the typing pause.
    fun text(edit: (Ledger) -> Ledger) {
        if (saving) return
        operations.trySend {
            val current = ledger ?: return@trySend
            if (current.draft == null) return@trySend
            ledger = edit(current)
            dirty = true
            pendingWrite?.cancel()
            pendingWrite = viewModelScope.launch {
                delay(250L)
                flush()
            }
        }
    }
    fun draftText(edit: (Draft) -> Draft) = text { it.copy(draft = edit(requireNotNull(it.draft))) }

    private suspend fun persistText() {
        pendingWrite?.cancel()
        pendingWrite = null
        if (!dirty) return
        val snapshot = requireNotNull(ledger)
        withContext(Dispatchers.IO) { store.persist(snapshot) }
        dirty = false
    }

    fun flush() {
        operations.trySend { persistText() }
    }

    fun change(after: () -> Unit = {}, edit: (Ledger) -> Ledger) {
        enqueue(after, false, edit)
    }

    private fun enqueue(after: () -> Unit, exclusive: Boolean, edit: (Ledger) -> Ledger) {
        if (cleared || saving) return
        if (exclusive) saving = true
        operations.trySend {
            try {
                persistText()
                val current = requireNotNull(ledger)
                val next = withContext(Dispatchers.IO) {
                    edit(current).also { store.persist(it) }
                }
                ledger = next
                if (!cleared) after()
            } finally {
                if (exclusive) saving = false
            }
        }
    }
    fun draft(edit: (Draft) -> Draft) = change { it.copy(draft = edit(requireNotNull(it.draft))) }
    fun start(issueNumber: Int? = null, follow: Boolean = false, room: String = "") {
        val data = ledger ?: return
        if (data.draft != null) return go(Screen.EDIT)
        gate(data.writable(play.isPro) && (!follow || data.canCompare(play.isPro))) {
            enqueue({ go(Screen.EDIT) }, true) {
                val next = it.begin(issueNumber, follow)
                if (room.isEmpty() || issueNumber != null) next else next.copy(draft = next.draft!!.copy(room = room))
            }
        }
    }
    fun verify(issueNumber: Int) {
        val state = ledger ?: return
        if (saving || state.job.issues.none { it.number == issueNumber && !it.verified }) return
        val pro = play.isPro
        gate(state.writable(pro) && state.canCompare(pro)) {
            enqueue({}, true) { it.verify(issueNumber, pro) }
        }
    }
    fun save(status: Status) {
        val pro = play.isPro
        val data = ledger ?: return
        val draft = data.draft ?: return
        gate(data.writable(pro) && (!draft.followUp || data.canCompare(pro))) {
            enqueue({ home() }, true) { it.save(pro, status) }
        }
    }
    fun photoResult(ok: Boolean) {
        val pending = ledger?.draft?.pending ?: return
        change({ viewModelScope.launch(Dispatchers.IO) { store.capture(pending).delete() } }) {
            val d = requireNotNull(it.draft)
            val photo = d.pending?.takeIf { p -> p.id == pending.id } ?: return@change it
            val file = store.capture(photo)
            if (ok) file.inputStream().use { input -> store.importPhoto(it.job, photo, input) }
            it.copy(draft = if (ok) d.attach(photo) else d.copy(pending = null))
        }
    }
    fun importPhotos(uris: List<Uri>) {
        if (uris.isEmpty()) return
        change {
            val d = requireNotNull(it.draft)
            require(uris.size <= 8 - d.photos.size)
            val updated = uris.distinct().fold(d) { current, uri ->
                val p = Photo()
                requireNotNull(getApplication<Application>().contentResolver.openInputStream(uri))
                    .use { input -> store.importPhoto(it.job, p, input) }
                current.attach(p)
            }
            it.copy(draft = updated)
        }
    }
    override fun onCleared() {
        cleared = true
        flush()
        operations.close()
        play.close()
    }
}

val Amber = Color(0xfff2a900)
val Graphite = Color(0xff14181f)
val Navy = Color(0xff152131)
val Ink @Composable get() = MaterialTheme.colorScheme.onSurface
val Slate @Composable get() = MaterialTheme.colorScheme.onSurfaceVariant
val Rule @Composable get() = MaterialTheme.colorScheme.outline
val Steel @Composable get() = MaterialTheme.colorScheme.primary
val Green @Composable get() = MaterialTheme.colorScheme.tertiary
val Red @Composable get() = MaterialTheme.colorScheme.error
val Signal @Composable get() = MaterialTheme.colorScheme.secondary
val LocalHost = staticCompositionLocalOf<MainActivity> { error("Activity required") }
val LocalLedger = compositionLocalOf<Ledger> { error("Journal required") }
val model @Composable get() = LocalHost.current.vm
val data @Composable get() = LocalLedger.current

@Composable private fun FieldApp(host: MainActivity) {
    val vm = host.vm
    val state = vm.ledger
    val dark = vm.forceDark ?: isSystemInDarkTheme()
    val colors = if (dark) darkColorScheme(
        background = Color(0xff10151c), surface = Color(0xff18202b),
        onSurface = Color(0xfff2f5f8), onSurfaceVariant = Color(0xffb7c3d1),
        outline = Color(0xff344153), primary = Color(0xff99bde8), secondary = Amber,
        tertiary = Color(0xff46d59f), error = Color(0xffff817b)
    ) else lightColorScheme(
        background = Color(0xfff4f4f0), surface = Color.White,
        onSurface = Graphite, onSurfaceVariant = Color(0xff556070),
        outline = Color(0xffdce0e6), primary = Color(0xff244b7a), secondary = Color(0xffd98a00),
        tertiary = Color(0xff0f8a5f), error = Color(0xffd1342f)
    )
    val system = LocalConfiguration.current
    val loc = remember(system, state?.language) {
        val conf = Configuration(system)
        state?.language?.takeIf { it.isNotEmpty() }?.let { conf.setLocale(Locale.forLanguageTag(it)) }
        val localized = host.createConfigurationContext(conf)
        // Preserve ActivityResultRegistryOwner and the window token through locale changes.
        object : ContextWrapper(host) {
            override fun getResources() = localized.resources
            override fun getAssets() = localized.assets
        }
    }
    val display = remember(state, loc) { state?.forDisplay(loc) }
    val paywall = vm.screen == Screen.PAYWALL
    SideEffect {
        val window = host.window
        androidx.core.view.WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = !dark && !paywall
            isAppearanceLightNavigationBars = !dark
        }
    }
    MaterialTheme(colorScheme = colors) {
        CompositionLocalProvider(LocalHost provides host, LocalContext provides loc,
            LocalConfiguration provides loc.resources.configuration, LocalContentColor provides Ink) {
            Box(Modifier.fillMaxSize()
                .background(if (paywall) Navy else colors.background)
                .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top))
                .background(colors.background).safeDrawingPadding().imePadding()) {
                if (display == null) CircularProgressIndicator(Modifier.align(Alignment.Center))
                else CompositionLocalProvider(LocalLedger provides display) {
                    BackHandler(vm.screen != Screen.HOME && vm.screen != Screen.EDIT) { vm.pop() }
                    key(display.selected) {
                        when (vm.screen) {
                            Screen.HOME -> Home()
                            Screen.JOBS -> Jobs()
                            Screen.EDIT -> display.draft?.let { Editor(it) }
                            Screen.DETAIL -> Detail()
                            Screen.CARD -> ShareCard()
                            Screen.BACKUP -> Backup()
                            Screen.PAYWALL -> Paywall()
                            Screen.SETTINGS -> Settings()
                            Screen.PRESETS -> Presets()
                            Screen.QUEUE -> Queue()
                        }
                    }
                }
                if (vm.error != 0) AlertDialog(onDismissRequest = { vm.error = 0 },
                    text = { Text(s(vm.error)) },
                    confirmButton = { TextButton(onClick = { vm.error = 0; if (state == null) vm.open() }) {
                        Text(s(if (state == null) R.string.retry else R.string.close))
                    } })
            }
        }
    }
}

@Composable fun Txt(text: String, size: Int = 15, color: Color = Ink, bold: Boolean = false,
    mono: Boolean = false, modifier: Modifier = Modifier, center: Boolean = false) {
    Text(text, modifier, color, size.sp, fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal,
        fontFamily = if (mono) FontFamily.Monospace else FontFamily.SansSerif,
        textAlign = if (center) TextAlign.Center else TextAlign.Start, lineHeight = (size + 4).sp)
}

@Composable fun Panel(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Surface(modifier.fillMaxWidth(), RoundedCornerShape(17.dp), shadowElevation = 1.dp) {
        Column(content = content)
    }
}

@Composable fun Action(text: String, modifier: Modifier = Modifier, fill: Color = Amber,
    enabled: Boolean = true, icon: ImageVector? = null, onClick: () -> Unit) {
    Surface(onClick = onClick, enabled = enabled, modifier = modifier.heightIn(min = 50.dp),
        color = if (enabled) fill else Rule, shape = RoundedCornerShape(14.dp)) {
        val tint = if (!enabled) Slate else if (fill == Amber) Graphite else Color.White
        Row(Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)) {
            if (icon != null) Icon(icon, null, Modifier.size(21.dp), tint = tint)
            Txt(text, 16, tint, true, center = true)
        }
    }
}

@Composable fun Glyph(icon: ImageVector, label: Int, onClick: () -> Unit) {
    IconButton(onClick = onClick) { Icon(icon, s(label)) }
}

@Composable fun Heading(id: Int) {
    val vm = model
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Glyph(Icons.Rounded.ChevronLeft, R.string.back) { vm.pop() }
        Txt(s(id), 19, bold = true, modifier = Modifier.weight(1f), center = true)
        Spacer(Modifier.width(48.dp))
    }
}

@Composable fun Sheet(title: Int, body: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().padding(horizontal = 16.dp)) {
        Heading(title)
        Column(Modifier.verticalScroll(rememberScrollState()).padding(vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp), content = body)
    }
}

@Composable fun Strip(content: @Composable RowScope.() -> Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(7.dp),
        Alignment.CenterVertically, content)
}

@Composable fun Chip(text: String, chosen: Boolean = false, click: () -> Unit) {
    val bg = if (chosen) Ink else MaterialTheme.colorScheme.surface
    Box(Modifier.heightIn(min = 44.dp).clip(RoundedCornerShape(22.dp)).clickable(onClick = click),
        contentAlignment = Alignment.Center) {
        Surface(shape = RoundedCornerShape(20.dp), color = bg, border = BorderStroke(1.dp, Rule)) {
            Txt(text, 14, if (chosen) MaterialTheme.colorScheme.surface else Ink, true,
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp))
        }
    }
}

@Composable fun Segments(labels: List<String>, index: Int, modifier: Modifier = Modifier, pick: (Int) -> Unit) {
    Row(modifier.background(Rule.copy(alpha = .78f), RoundedCornerShape(10.dp)).padding(2.dp),
        verticalAlignment = Alignment.CenterVertically) {
        labels.forEachIndexed { i, label ->
            Box(Modifier.weight(1f).heightIn(min = 40.dp).clip(RoundedCornerShape(9.dp))
                .background(if (i == index) MaterialTheme.colorScheme.surface else Color.Transparent)
                .clickable { pick(i) }.padding(4.dp), contentAlignment = Alignment.Center) {
                Txt(label, 13, if (i == index) Ink else Slate, true, center = true)
            }
        }
    }
}

@Composable fun PaneIcon(tint: Color, curtain: Boolean? = null) {
    Canvas(Modifier.size(24.dp)) {
        val unit = size.width / 24f
        val radius = CornerRadius(2f * unit)
        val x = 2f * unit
        if (curtain == null) {
            for (left in listOf(x, 13f * unit)) {
                drawRoundRect(tint, Offset(left, x), Size(9f * unit, 20f * unit), radius)
            }
        } else {
            val frame = Offset(x, 4f * unit)
            drawRoundRect(tint, frame, Size(20f * unit, 16f * unit), radius, style = Stroke(1.8f * unit))
            if (curtain) drawRect(tint, frame, Size(10f * unit, 16f * unit))
            else drawLine(tint, Offset(size.width / 2, frame.y), Offset(size.width / 2, 20f * unit), 1.8f * unit)
        }
    }
}

@Composable private fun Home() {
    val vm = model
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 16.dp)) {
            when (vm.tab) {
                0 -> Walk()
                1 -> Recheck()
                else -> Handover()
            }
        }
        HorizontalDivider(color = Rule)
        Row(Modifier.background(MaterialTheme.colorScheme.surface)) {
            listOf(R.string.walk to Icons.Rounded.ListAlt, R.string.recheck to null,
                R.string.handover to Icons.Rounded.Description).forEachIndexed { i, (name, icon) ->
                val tint = if (vm.tab == i) Signal else Slate
                Column(Modifier.weight(1f).testTag("tab$i").clickable { vm.tab = i }.padding(vertical = 9.dp),
                    horizontalAlignment = Alignment.CenterHorizontally) {
                    if (icon == null) PaneIcon(tint) else Icon(icon, null, tint = tint)
                    Txt(s(name), 12, if (i == vm.tab && Ink == Graphite) Color(0xff935600) else tint, true)
                }
            }
        }
    }
}

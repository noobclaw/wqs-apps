package com.qunsheng.lotmatte

import android.content.Intent
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import androidx.core.content.FileProvider
import com.google.android.play.core.review.ReviewManagerFactory
import java.util.Locale

val tags = listOf("en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it")
val languageNames = listOf("English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano")
val sora = FontFamily(Font(R.font.sora_semibold,FontWeight.SemiBold))
val small = RoundedCornerShape(6.dp)
val panel = RoundedCornerShape(14.dp)
val frame = RoundedCornerShape(24.dp)
val studioColors: ColorScheme @Composable get() = MaterialTheme.colorScheme
val large: Boolean @Composable get() = LocalDensity.current.fontScale > 1.18f
val stacked: Boolean @Composable get() = large || LocalLanguage.current !in listOf("en","zh-Hant","zh-Hans","ja")
private val LocalLanguage = compositionLocalOf { "en" }
@Composable fun tr(key: Int): String {
    val ctx = LocalContext.current
    val cfg = LocalConfiguration.current
    val lang = LocalLanguage.current
    val translated = remember(ctx,cfg,lang) {
        ctx.createConfigurationContext(Configuration(cfg).apply { setLocale(Locale.forLanguageTag(lang)) })
    }
    return translated.getString(key)
}

class MainActivity : ComponentActivity() {
    val vm by viewModels<Workbench>()
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent { Root(isSystemInDarkTheme()) }
    }
    override fun onResume() {
        super.onResume()
        vm.billing.refresh()
    }
    fun requestRating() {
        val client = ReviewManagerFactory.create(this)
        client.requestReviewFlow().addOnSuccessListener { client.launchReviewFlow(this,it) }
    }
    fun rateInStore() {
        try {
            startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("market://details?id=com.qunsheng.lotmatte")))
        } catch (_: android.content.ActivityNotFoundException) {
            openPage("https://play.google.com/store/apps/details?id=com.qunsheng.lotmatte")
        }
    }
    fun openPage(url: String) {
        try { startActivity(Intent(if (url.startsWith("mailto:")) Intent.ACTION_SENDTO else Intent.ACTION_VIEW,Uri.parse(url))) }
        catch (_: android.content.ActivityNotFoundException) { vm.error = R.string.error_message }
    }

    @Composable fun Root(dark: Boolean) {
        val m = vm
        val colors = if (dark) darkColorScheme(
            background=Color(0xff131615),surface=Color(0xff1c211f),surfaceVariant=Color(0xff262d2a),
            onSurface=Color(0xfff1f4f2),onSurfaceVariant=Color(0xff9eaaa4),outline=Color(0xff313a36),
            primary=Color(0xff3ad18f),onPrimary=Color(0xff131615)
        ) else lightColorScheme(
            background=Color(0xfff4f4f0),surface=Color.White,surfaceVariant=Color(0xffe9eae3),
            onSurface=Color(0xff141816),onSurfaceVariant=Color(0xff525c57),outline=Color(0xffd7dbd5),
            primary=Color(0xff127a4e),onPrimary=Color.White
        )
        val shareLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { m.share = null }
        LaunchedEffect(m.share) {
            val file = m.share ?: return@LaunchedEffect
            val uri = FileProvider.getUriForFile(this@MainActivity,"$packageName.files",file)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = if (file.extension=="zip") "application/zip" else "image/png"
                putExtra(Intent.EXTRA_STREAM,uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            shareLauncher.launch(Intent.createChooser(send,null))
        }
        LaunchedEffect(m.billing.pro) { if (m.billing.pro && m.page == Page.PAYWALL) m.page = Page.HOME }
        LaunchedEffect(m.review,m.busy,m.page,m.error,m.share) {
            if (!m.review || m.share!=null || m.busy || m.error!=0 || m.page!=Page.HOME) return@LaunchedEffect
            m.review = false
            val now = System.currentTimeMillis()
            if (m.state.review(now,m.state.items.any { it.stage == Stage.FAILED })) {
                m.update(m.state.copy(last=now))
                requestRating()
            }
        }
        BackHandler(m.page != Page.HOME) { if (!m.busy) m.back() }
        MaterialTheme(colorScheme=colors) {
            CompositionLocalProvider(LocalLanguage provides m.state.language, LocalContentColor provides colors.onSurface) {
                Box(Modifier.fillMaxSize().background(colors.background).safeDrawingPadding()) {
                    key(m.page) {
                        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=16.dp).padding(bottom=20.dp),
                            verticalArrangement=Arrangement.spacedBy(10.dp),horizontalAlignment=Alignment.CenterHorizontally) {
                            when (m.page) {
                                Page.HOME -> Home(m)
                                Page.REFINE -> Refine(m)
                                Page.SETTINGS -> Settings(this@MainActivity,m)
                                Page.PAYWALL -> Paywall(this@MainActivity,m)
                                Page.OUTPUT -> Output(m)
                                Page.CARD -> { Header(m,R.string.card); ShareCard(m,false) }
                            }
                        }
                    }
                    if (m.busy) {
                        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha=0.08f))
                            .clickable(interactionSource=remember { androidx.compose.foundation.interaction.MutableInteractionSource() },indication=null) {},
                            contentAlignment=Alignment.BottomCenter) {
                            Row(Modifier.clip(panel).background(colors.surface).padding(16.dp),verticalAlignment=Alignment.CenterVertically) {
                                CircularProgressIndicator(Modifier.size(24.dp))
                                Text("  ${m.progress} / ${m.state.items.size}")
                            }
                        }
                    }
                }
                val notice = m.error
                if (notice != 0) AlertDialog(onDismissRequest={ m.error=0 },text={ Text(tr(notice)) },
                    confirmButton={ TextButton(onClick={ m.error=0 }) { Text(tr(R.string.close_action)) } })
            }
        }
    }
}

@Composable fun Header(m: Workbench, key: Int, finish: (() -> Unit)? = null) {
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
        IconButton(onClick={ m.back() }) { Icon(Icons.Outlined.ChevronLeft,tr(R.string.back)) }
        Text(tr(key),Modifier.weight(1f),textAlign=TextAlign.Center,fontSize=19.sp,fontWeight=FontWeight.Bold)
        if (finish != null) TextButton(onClick=finish) { Text(tr(R.string.done)) } else Spacer(Modifier.width(48.dp))
    }
}
@Composable fun Action(key: Int, primary: Boolean = false, modifier: Modifier = Modifier, icon: ImageVector? = null, enabled: Boolean = true, run: () -> Unit) {
    val c = studioColors
    Surface(onClick=run,enabled=enabled,modifier=modifier.alpha(if (enabled) 1f else 0.45f).fillMaxWidth().heightIn(min=52.dp),shape=panel,
        color=if(primary) c.primary else c.surface,contentColor=if(primary) c.onPrimary else c.primary) {
        Row(Modifier.padding(10.dp),horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically) {
            if (icon != null && !large) { Icon(icon,null,Modifier.size(18.dp)); Spacer(Modifier.width(6.dp)) }
            Text(tr(key),fontSize=15.sp,fontWeight=FontWeight.Bold,textAlign=TextAlign.Center)
        }
    }
}
@Composable fun Actions(left: @Composable (Modifier)->Unit, right: @Composable (Modifier)->Unit) {
    if (stacked) { left(Modifier); right(Modifier) }
    else Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)) {
        left(Modifier.weight(1f)); right(Modifier.weight(1.17f))
    }
}

@Composable fun Backdrop(index: Int, modifier: Modifier) {
    Canvas(modifier.clipToBounds()) {
        drawRect(listOf(Color(0xfff8f9f7),Color.White,Color(0xff111315),Color(0xffe7ddcc))[index])
        if (index==0) {
            val s = minOf(12.dp.toPx(),size.width/4f).coerceAtLeast(1f)
            for (y in 0..(size.height/s).toInt()) for (x in y%2..(size.width/s).toInt() step 2)
                drawRect(Color(0xffe7eae6),Offset(x*s,y*s),Size(s,s))
        }
    }
}
@Composable fun Keys(m: Workbench, compact: Boolean = false) {
    val c = studioColors
    val keys = listOf(R.string.alpha,R.string.white,R.string.dark,R.string.warm)
    val cols = when { compact -> 4; large -> 1; stacked -> 2; else -> 4 }
    for (part in keys.indices.toList().chunked(cols)) {
        Row(Modifier.fillMaxWidth().padding(horizontal=6.dp),horizontalArrangement=Arrangement.spacedBy(4.dp)) {
            for (i in part) {
                val selected = m.inspect==i
                Box(Modifier.weight(1f).heightIn(min=46.dp).clickable { m.inspect=i },contentAlignment=Alignment.Center) {
                    Row(Modifier.fillMaxWidth().clip(CircleShape).background(if(selected) c.primary else c.surfaceVariant).padding(vertical=8.dp),
                        horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically) {
                        Backdrop(i,Modifier.size(if(compact) 23.dp else 13.dp).clip(CircleShape).border(0.5.dp,c.outline,CircleShape))
                        if (!compact) Text(" "+tr(keys[i]),fontSize=12.sp,fontWeight=FontWeight.SemiBold,color=if(selected) c.onPrimary else c.onSurface)
                    }
                }
            }
        }
    }
}

@Composable fun MatteCoverageStrip(item: Item) {
    val c = studioColors
    val coverage = String.format(Locale.ROOT,"%.1f%%",item.coverage*100)+" "+tr(R.string.subject)
    val dimensions = "${item.width}×${item.height}"
    val halo = if(item.recipe.halo) "✓ "+tr(R.string.active) else ""
    Column(Modifier.padding(horizontal=14.dp,vertical=10.dp),verticalArrangement=Arrangement.spacedBy(6.dp)) {
        HorizontalDivider(color=c.outline)
        if (stacked) {
            Text(coverage,color=c.primary)
            Text(dimensions)
            if (halo.isNotEmpty()) Text(halo,color=c.primary)
        } else Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween) {
            Text(coverage,fontSize=12.sp,color=c.primary,fontWeight=FontWeight.Bold)
            Text(dimensions,fontSize=12.sp)
            Text(halo,fontSize=12.sp,color=c.primary,fontWeight=FontWeight.Bold)
        }
        Box(Modifier.fillMaxWidth().height(9.dp).clip(CircleShape)) {
            Backdrop(0,Modifier.fillMaxSize())
            Box(Modifier.fillMaxHeight().fillMaxWidth(item.coverage.coerceIn(0f,1f)).background(c.primary))
        }
    }
}
@Composable fun Preview(m: Workbench, item: Item, thumb: Boolean) {
    val bitmap = remember(item,m.state.format.ratio,m.state.format.fill) {
        BitmapFactory.decodeFile(m.disk.file(item.id+if (thumb) "-thumb.png" else ".png").path)
    }
    if (bitmap != null) Image(bitmap.asImageBitmap(),null,Modifier.fillMaxSize(),contentScale=ContentScale.Fit)
}

@Composable fun Home(m: Workbench) {
    val c = studioColors
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia()) {
        if (it.isNotEmpty()) m.importPhotos(it)
    }
    val add: () -> Unit = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
        Text("LotMatte",Modifier.weight(1f),fontFamily=sora,fontWeight=FontWeight.SemiBold,fontSize=if(large) 20.sp else 28.sp)
        IconButton(onClick={ m.page=Page.CARD },enabled=m.item?.stage==Stage.READY) { Icon(Icons.Outlined.IosShare,tr(R.string.share)) }
        IconButton(onClick={ m.page=Page.SETTINGS }) { Icon(Icons.Outlined.Settings,tr(R.string.settings)) }
    }
    Column(Modifier.fillMaxWidth().clip(frame).background(c.surface).border(1.dp,c.outline,frame)) {
        val current = m.item
        Box(Modifier.fillMaxWidth().height(288.dp)) {
            Backdrop(m.inspect,Modifier.fillMaxSize())
            if (current != null && current.stage == Stage.READY) {
                Preview(m,current,false)
                IconButton(onClick={ m.page=Page.REFINE },modifier=Modifier.align(Alignment.TopEnd).padding(8.dp).background(c.surface,CircleShape)) {
                    Icon(Icons.Outlined.OpenInFull,tr(R.string.refine),Modifier.size(19.dp))
                }
            }
        }
        Spacer(Modifier.height(4.dp))
        Keys(m)
        if (current!=null && current.stage == Stage.READY) MatteCoverageStrip(current)
        if (m.busy) LinearProgressIndicator(progress={ m.progress.toFloat()/maxOf(1,m.state.items.size) },modifier=Modifier.fillMaxWidth())
    }
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.SpaceBetween) {
        Text(tr(R.string.batch),fontWeight=FontWeight.Bold)
        Text("${m.ready.size} / ${m.state.items.size} "+tr(R.string.ready),fontSize=13.sp,color=c.onSurfaceVariant)
    }
    LazyRow(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)) {
        items(m.state.items,key={ it.id }) { item ->
            val ready = item.stage==Stage.READY
            Box(Modifier.size(80.dp).clip(panel).background(Color.White)
                .border(2.dp,if (m.selected==item.id) c.primary else Color.Transparent,panel)
                .clickable { m.selected=item.id; if(ready) m.page=Page.REFINE }) {
                if (ready) Preview(m,item,true)
                Icon(if(ready) Icons.Outlined.CheckCircle else Icons.Outlined.Info,item.name,
                    Modifier.align(Alignment.TopEnd).padding(4.dp).size(17.dp).background(Color.White,CircleShape),
                    tint=if(item.stage==Stage.FAILED) Color.Red else Color(0xff127a4e))
            }
        }
        item {
            Box(Modifier.size(80.dp).clip(panel).background(c.surfaceVariant).clickable(onClick=add),contentAlignment=Alignment.Center) {
                Icon(Icons.Outlined.Add,null,tint=c.primary)
            }
        }
    }
    Options(m)
    Actions({ Action(R.string.add,false,it,Icons.Outlined.Add,run=add) },
        { Action(R.string.export_batch,true,it,Icons.Outlined.IosShare) { m.page=Page.OUTPUT } })
    if (m.state.items.any { it.stage==Stage.FAILED }) Action(R.string.retry) { m.process(retry=true) }
    Action(R.string.process) { m.process() }
}

@Composable fun Options(m: Workbench) {
    val f = m.state.format
    val list = listOf(listOf("1:1","4:5",tr(R.string.original)),listOf("70%","80%","88%"),
        listOf(tr(R.string.transparent),tr(R.string.pure)+" PNG",tr(R.string.pure)+" JPEG"))
    val values = listOf(list[0][f.ratio],"${f.fill}%",listOf("PNG",tr(R.string.white)+" PNG","JPEG")[f.kind])
    val icons = listOf(Icons.Outlined.AspectRatio,Icons.Outlined.ZoomIn,Icons.Outlined.Layers)
    @Composable fun Choice(i: Int, modifier: Modifier) {
        var open by remember { mutableStateOf(false) }
        Box(modifier) {
            Row(Modifier.fillMaxWidth().heightIn(min=52.dp).clickable { open=true },verticalAlignment=Alignment.CenterVertically,
                horizontalArrangement=Arrangement.Center) {
                Icon(icons[i],null,Modifier.size(18.dp),tint=studioColors.onSurfaceVariant)
                Text(" "+values[i],fontWeight=FontWeight.Bold,fontSize=15.sp)
                Icon(Icons.Outlined.ExpandMore,null,Modifier.size(18.dp))
            }
            DropdownMenu(expanded=open,onDismissRequest={ open=false }) {
                list[i].forEachIndexed { j,title ->
                    DropdownMenuItem(text={ Text(title) },onClick={
                        open=false
                        when (i) {
                            0 -> m.process(f.copy(ratio=j))
                            1 -> m.process(f.copy(fill=listOf(70,80,88)[j]))
                            else -> {
                                m.inspect=if(j==0) 0 else 1
                                m.update(m.state.copy(format=f.copy(kind=j)))
                            }
                        }
                    })
                }
            }
        }
    }
    val base = Modifier.fillMaxWidth().clip(panel).background(studioColors.surface)
    if (large || f.kind==1 || f.ratio==2) Column(base) { for(i in 0..2) Choice(i,Modifier) }
    else Row(base) { for(i in 0..2) Choice(i,Modifier.weight(1f)) }
}

@Composable fun Output(m: Workbench) {
    val folder = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        val mode = m.pending
        if (uri!=null && mode!=null) m.export(mode,uri)
        m.pending=null
    }
    fun save(mode: Delivery) {
        if (!m.allowed(mode)) return
        if (Build.VERSION.SDK_INT >= 29) m.export(mode)
        else { m.pending=mode; folder.launch(null) }
    }
    Header(m,R.string.export_batch)
    Options(m)
    val f = m.state.format
    OutlinedTextField(f.prefix,{ m.update(m.state.copy(format=f.copy(prefix=it)),debounce=true) },label={ Text(tr(R.string.prefix)) },singleLine=true)
    Text(f.name(1))
    if (!m.billing.pro) Text(tr(R.string.trial)+" · "+maxOf(0,5-m.state.counted.size))
    Action(R.string.naming,true,enabled=m.ready.isNotEmpty()) { m.export(Delivery.ZIP) }
    Action(R.string.save_all,enabled=m.ready.isNotEmpty()) { save(Delivery.PHOTOS) }
    Action(R.string.save_one,enabled=m.item?.stage == Stage.READY) { save(Delivery.ONE) }
    if(m.item!=null) Action(R.string.remove_item) { m.remove() }
}

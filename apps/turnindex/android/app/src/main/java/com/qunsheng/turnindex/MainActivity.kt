package com.qunsheng.turnindex

import android.content.Intent
import android.content.res.Configuration
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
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
val displayFont = FontFamily(Font(R.font.space_grotesk_semibold,FontWeight.SemiBold))
val small = RoundedCornerShape(8.dp)
val panel = RoundedCornerShape(16.dp)
val frame = RoundedCornerShape(24.dp)
val palette: ColorScheme @Composable get() = MaterialTheme.colorScheme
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
    override fun onStop() {
        vm.pausePlayback()
        super.onStop()
    }
    fun openStoreListing() {
        try {
            startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("market://details?id=com.qunsheng.turnindex")))
        } catch(_:android.content.ActivityNotFoundException) {
            openPage("https://play.google.com/store/apps/details?id=com.qunsheng.turnindex")
        }
    }
    fun requestRating() {
        val client = ReviewManagerFactory.create(this)
        client.requestReviewFlow().addOnSuccessListener { client.launchReviewFlow(this,it) }
    }
    fun openPage(url: String) {
        try { startActivity(Intent(if (url.startsWith("mailto:")) Intent.ACTION_SENDTO else Intent.ACTION_VIEW,Uri.parse(url))) }
        catch (_: android.content.ActivityNotFoundException) { vm.error = R.string.error_message }
    }

    @Composable fun Root(dark: Boolean) {
        val m=vm
        val colors=if(dark) darkColorScheme(
            background=Color(0xff171412),surface=Color(0xff221e1b),surfaceVariant=Color(0xff2d2723),
            onSurface=Color(0xfff6f1ea),onSurfaceVariant=Color(0xffaca197),outline=Color(0xff3b332d),
            primary=Color(0xfff08a54),onPrimary=Color(0xff171412)
        ) else lightColorScheme(
            background=Color(0xfffaf7f2),surface=Color.White,surfaceVariant=Color(0xfff1ebe2),
            onSurface=Color(0xff1c1714),onSurfaceVariant=Color(0xff695e56),outline=Color(0xffe2d9ce),
            primary=Color(0xffc4511d),onPrimary=Color.White
        )
        val launcher=rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) {
            m.share=null
        }
        LaunchedEffect(m.share) {
            val file=m.share ?: return@LaunchedEffect
            try {
                val uri=FileProvider.getUriForFile(this@MainActivity,"$packageName.files",file)
                val send=Intent(Intent.ACTION_SEND).apply {
                    type=when(file.extension) {
                        "png" -> "image/png"
                        "zip" -> "application/zip"
                        "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                        "md" -> "text/markdown"
                        else -> "text/plain"
                    }
                    putExtra(Intent.EXTRA_STREAM,uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                val callback=Intent("$packageName.EXPORTED").setPackage(packageName)
                val signal=android.app.PendingIntent.getBroadcast(this@MainActivity,0,callback,
                    android.app.PendingIntent.FLAG_ONE_SHOT or android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_CANCEL_CURRENT)
                launcher.launch(Intent.createChooser(send,null,signal.intentSender))
            } catch(_:Exception) { m.share=null; m.error=R.string.error_message }
        }
        DisposableEffect(m) {
            val receiver=object:android.content.BroadcastReceiver() {
                override fun onReceive(context:android.content.Context,intent:Intent) {
                    m.review=m.eligible
                    m.eligible=false
                }
            }
            androidx.core.content.ContextCompat.registerReceiver(this@MainActivity,receiver,android.content.IntentFilter("$packageName.EXPORTED"),androidx.core.content.ContextCompat.RECEIVER_NOT_EXPORTED)
            onDispose { unregisterReceiver(receiver) }
        }
        LaunchedEffect(m.review,m.share,m.page,m.error,m.running,m.importing) {
            if(m.review && m.share==null) {
                m.review=false
                val now=System.currentTimeMillis()
                if(m.state.review(now,true,m.running || m.importing || m.error!=0 || m.page==Page.PAYWALL) &&
                    m.update(m.state.copy(last=now))) requestRating()
            }
        }
        BackHandler(m.page!=Page.HOME) { m.back() }
        MaterialTheme(colorScheme=colors) {
            CompositionLocalProvider(LocalLanguage provides m.state.language,LocalContentColor provides colors.onSurface) {
                Box(Modifier.fillMaxSize().background(colors.background).safeDrawingPadding().imePadding()) {
                    key(m.page) {
                        if(m.page==Page.HOME) Home(m) else {
                            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
                                verticalArrangement=Arrangement.spacedBy(14.dp)) {
                                val title=when(m.page) {
                                    Page.SETTINGS -> R.string.settings
                                    Page.SPEAKERS -> R.string.roster
                                    Page.GLOSSARY -> R.string.glossary
                                    Page.OUTPUT -> R.string.export_title
                                    Page.CARD -> R.string.card
                                    else -> 0
                                }
                                Row(verticalAlignment=Alignment.CenterVertically) {
                                    IconButton(onClick={m.back()}) { Icon(Icons.Outlined.Close,tr(R.string.done)) }
                                    if(title!=0) Text(tr(title),fontFamily=displayFont,fontSize=23.sp,lineHeight=30.sp)
                                }
                                when(m.page) {
                                    Page.SETTINGS -> Settings(this@MainActivity,m)
                                    Page.PAYWALL -> Paywall(this@MainActivity,m)
                                    Page.OUTPUT -> Output(m)
                                    Page.SPEAKERS,Page.GLOSSARY -> Roster(m)
                                    Page.CARD -> ShareCard(m)
                                    else -> Unit
                                }
                            }
                        }
                    }
                    if(m.importing) CircularProgressIndicator(Modifier.align(Alignment.Center))
                    if(m.error!=0) AlertDialog(onDismissRequest={m.error=0},text={Text(tr(m.error))},
                        confirmButton={TextButton(onClick={m.error=0}) { Text(tr(R.string.done)) }})
                }
            }
        }
    }
}

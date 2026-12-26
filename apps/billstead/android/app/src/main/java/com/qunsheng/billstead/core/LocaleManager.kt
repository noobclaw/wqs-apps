package com.qunsheng.billstead.core

import android.content.res.Configuration
import android.view.ContextThemeWrapper
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import com.qunsheng.billstead.R
import java.util.Locale

val languages = listOf("en","zh-Hant","zh-CN","ja","ko","de","fr","es","pt-BR","it")
val LocalLocale = compositionLocalOf { Locale.getDefault() }

@Composable
fun Localized(tag: String, content: @Composable () -> Unit) {
    val base = LocalContext.current
    val config = LocalConfiguration.current
    val locale = if (tag.isEmpty()) config.locales[0] else Locale.forLanguageTag(tag)
    val localized = remember(base, config, locale) {
        // Preserve the Activity in the wrapper chain for ActivityResultRegistryOwner.
        ContextThemeWrapper(base, R.style.AppTheme).apply {
            applyOverrideConfiguration(Configuration(config).apply { setLocale(locale) })
        }
    }
    CompositionLocalProvider(LocalLocale provides locale, LocalContext provides localized,
        LocalConfiguration provides localized.resources.configuration, content = content)
}

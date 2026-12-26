// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text

// The Arcade Night look (docs/superpowers/specs/2026-12-13-arcade-ui-design.md): the pixel font for names
// and titles, the system font for anything that is a sentence, consoles by name and colour, no artwork.
val night = Brush.radialGradient(listOf(Color(0xFF2B1D6B), Color(0xFF120C2A), Color(0xFF08061A)), radius = 1400f)
val panel = Color(0xFF1C1440)
val raised = Color(0xFF2B1D6B)
val teal = Color(0xFF6BF5DC)
val pink = Color(0xFFF2607A)
val lavender = Color(0xFFB9A9FF)
val gold = Color(0xFFFFD166)
val ink = Color(0xFFE9E6FF)
val consoleColours = listOf(teal, lavender, pink, gold)

@Composable
fun pixelFont(): FontFamily {
    val context = LocalContext.current
    return remember { FontFamily(Font("PressStart2P-Regular.ttf", context.assets)) }
}

/** Something the remote can land on and select. `first` takes the focus when it appears. */
@Composable
fun MenuRow(label: String, first: Boolean, modifier: Modifier = Modifier, family: FontFamily? = null, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val requester = remember { FocusRequester() }
    Row(
        modifier
            .focusRequester(requester)
            .onFocusChanged { focused = it.isFocused }
            .background(if (focused) panel else Color.Transparent)
            .border(2.dp, if (focused) teal else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 12.dp),
    ) {
        Text(label, color = if (focused) Color.White else ink, fontSize = if (family == null) 20.sp else 12.sp, fontFamily = family)
    }
    if (first) LaunchedEffect(Unit) { requester.requestFocus() }
}

/** How games are drawn. The player library has these filters and no others. */
enum class Look(val label: String, val about: String) {
    TV("Old TV", "Scanlines and a soft glow, like the TVs these games were made for."),
    SHARP("Sharp pixels", "Every pixel a clean square."),
    SMOOTH("Smooth", "Pixels blended together.");

    /** The one the pause menu moves to next. */
    fun next(): Look = entries[(ordinal + 1) % entries.size]

    companion object {
        fun named(name: String?): Look = entries.firstOrNull { it.name == name } ?: TV
    }
}

fun savedLook(context: Context): Look =
    Look.named(context.getSharedPreferences("settings", Context.MODE_PRIVATE).getString("look", null))

fun saveLook(context: Context, look: Look) {
    context.getSharedPreferences("settings", Context.MODE_PRIVATE).edit().putString("look", look.name).apply()
}

/** A games folder as the settings screen names it: "Drive › Games", not "/storage/1A2B-3C4D/Games". */
fun place(path: String): String {
    val parts = path.removePrefix("/storage/").split("/").filter { it.isNotEmpty() }
    val own = parts.firstOrNull() == "emulated"
    return (listOf(if (own) "This box" else "Drive") + parts.drop(if (own) 2 else 1)).joinToString(" › ")
}

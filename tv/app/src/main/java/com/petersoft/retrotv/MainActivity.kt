// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import java.io.File
import kotlin.concurrent.thread

/** RetroTV's own games folder. Games usually come from a drive instead: see `volumes`. */
fun library(context: Context): File = File(context.getExternalFilesDir(null) ?: context.filesDir, "Library")

/** The storage the app may look for libraries on, once the user has allowed it; none before. */
fun volumes(context: Context): List<String> =
    if (context.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) emptyList()
    else volumeRoots(context.getExternalFilesDirs(null).map { it?.absolutePath }).let { it + otherMounts(File("/storage"), it) }

/** What the home screen shows. `getting` is the console whose emulator is downloading. */
data class HomeState(
    val systems: List<GameSystem> = emptyList(),
    val games: List<Game> = emptyList(),
    val getting: String? = null,
    val message: String = "Starting…",
    val ready: Boolean = false,
)

class MainActivity : ComponentActivity() {
    private val state = mutableStateOf(HomeState())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { Home(state.value, ::play) }
        // Asked once, at first start: without it only RetroTV's own folder is read.
        if (savedInstanceState == null && checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE), 1)
        }
        thread { run() }
    }

    /** Games may have been added while RetroTV was in the background. */
    override fun onResume() {
        super.onResume()
        if (!state.value.ready) return
        thread {
            val reply = ask(Requests.state(volumes(this)))
            if (reply.error == null) state.value = state.value.copy(systems = reply.systems, games = reply.games)
        }
    }

    /** Starts the core, then downloads the emulator of every console that lacks one. */
    private fun run() {
        val started = try {
            ask(
                Requests.start(
                    resources().absolutePath, cacheDir.absolutePath, filesDir.absolutePath,
                    Build.SUPPORTED_ABIS.first(), library(this).absolutePath, volumes(this),
                ),
            )
        } catch (error: UnsatisfiedLinkError) {
            Log.e("RetroTV", "core missing", error)
            state.value = HomeState(message = "This copy of RetroTV is incomplete. Install it again.")
            return
        }
        if (started.error != null) {
            state.value = HomeState(message = started.error)
            return
        }
        var latest = started
        var problem: String? = null
        for (system in started.systems.filter { !it.installed }) {
            state.value = HomeState(latest.systems, latest.games, system.id, "Getting emulators…")
            val reply = ask(Requests.install(system.id))
            if (reply.error != null) problem = reply.error else latest = reply
        }
        // The user may have allowed storage, or plugged a drive in, while the emulators were downloading.
        ask(Requests.state(volumes(this))).takeIf { it.error == null }?.let { latest = it }
        state.value = HomeState(latest.systems, latest.games, null, problem ?: "Version ${started.version}", ready = true)
    }

    private fun play(game: Game) {
        startActivity(
            Intent(this, PlayerActivity::class.java)
                .putExtra(PlayerActivity.CORE, game.core).putExtra(PlayerActivity.GAME, game.path)
                .putExtra(PlayerActivity.SYSTEM, game.system),
        )
    }

    private fun ask(request: String): Reply {
        val text = Core.handle(request)
        Log.i("RetroTV", "core $text")
        return Reply.parse(text)
    }

    /** The core's data files, copied out of the APK, where it cannot read them. */
    private fun resources(): File {
        val folder = File(filesDir, "resources").apply { mkdirs() }
        for (name in assets.list("").orEmpty().filter { '.' in it }) {
            runCatching {
                assets.open(name).use { input -> File(folder, name).outputStream().use { input.copyTo(it) } }
            }
        }
        return folder
    }
}

// The Arcade Night look (docs/superpowers/specs/2026-12-13-arcade-ui-design.md): the pixel font for names
// and titles, the system font for anything that is a sentence, consoles by name and colour, no artwork.
private val night = Brush.radialGradient(listOf(Color(0xFF2B1D6B), Color(0xFF120C2A), Color(0xFF08061A)), radius = 1400f)
private val panel = Color(0xFF1C1440)
private val teal = Color(0xFF6BF5DC)
private val pink = Color(0xFFF2607A)
private val lavender = Color(0xFFB9A9FF)
private val gold = Color(0xFFFFD166)
private val text = Color(0xFFE9E6FF)
private val consoleColours = listOf(teal, lavender, pink, gold)

/** A line of the home list: a console's heading, or one of its games. */
sealed class Line {
    data class Heading(val name: String, val colour: Int) : Line()
    data class Entry(val game: Game) : Line()
}

/** Games under their console's heading, consoles in the core's order, each keeping its colour (an index). */
fun lines(systems: List<GameSystem>, games: List<Game>): List<Line> =
    systems.withIndex().flatMap { (index, system) ->
        val own = games.filter { it.system == system.id }
        if (own.isEmpty()) emptyList() else listOf(Line.Heading(system.name, index % 4)) + own.map { Line.Entry(it) }
    }

@Composable
fun Home(state: HomeState, play: (Game) -> Unit) {
    val context = LocalContext.current
    val pixel = remember { FontFamily(Font("PressStart2P-Regular.ttf", context.assets)) }
    Column(
        Modifier.fillMaxSize().background(night).padding(horizontal = 64.dp, vertical = 36.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            "RETROTV", color = teal, fontSize = 30.sp, fontFamily = pixel,
            style = TextStyle(shadow = Shadow(color = teal, blurRadius = 24f)),
        )
        Spacer(Modifier.height(24.dp))
        if (state.games.isEmpty()) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.Center) {
                state.systems.forEachIndexed { index, system ->
                    Row(Modifier.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(system.name.uppercase(), color = consoleColours[index % 4], fontSize = 13.sp, fontFamily = pixel)
                        Spacer(Modifier.width(20.dp))
                        Text(status(system, state.getting), color = lavender, fontSize = 18.sp)
                    }
                }
                if (state.ready) {
                    Spacer(Modifier.height(28.dp))
                    Text("INSERT GAMES", color = pink, fontSize = 16.sp, fontFamily = pixel)
                    Spacer(Modifier.height(12.dp))
                    Text(
                        "Plug in a USB drive that holds your games. RetroTV looks for a folder per console: " +
                            state.systems.joinToString(", ") { it.id } + ".",
                        color = text, fontSize = 18.sp,
                    )
                }
            }
        } else {
            val all = lines(state.systems, state.games)
            val first = all.indexOfFirst { it is Line.Entry }
            LazyColumn(Modifier.weight(1f).fillMaxWidth()) {
                itemsIndexed(all) { index, line ->
                    when (line) {
                        is Line.Heading -> Text(
                            line.name.uppercase(), color = consoleColours[line.colour], fontSize = 13.sp, fontFamily = pixel,
                            modifier = Modifier.padding(top = 20.dp, bottom = 8.dp),
                        )
                        is Line.Entry -> GameRow(line.game, index == first) { play(line.game) }
                    }
                }
            }
        }
        Spacer(Modifier.height(16.dp))
        Text(state.message, color = lavender, fontSize = 15.sp)
    }
}

/** One game. The first takes the remote's focus when the list appears. */
@Composable
fun GameRow(game: Game, first: Boolean, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val requester = remember { FocusRequester() }
    Row(
        Modifier.fillMaxWidth()
            .focusRequester(requester)
            .onFocusChanged { focused = it.isFocused }
            .background(if (focused) panel else Color.Transparent)
            .border(2.dp, if (focused) teal else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 12.dp),
    ) {
        Text(game.name, color = if (focused) Color.White else text, fontSize = 20.sp)
    }
    if (first) LaunchedEffect(Unit) { requester.requestFocus() }
}

fun status(system: GameSystem, getting: String?): String = when {
    system.installed -> "Ready"
    system.id == getting -> "Getting…"
    else -> "Not ready"
}

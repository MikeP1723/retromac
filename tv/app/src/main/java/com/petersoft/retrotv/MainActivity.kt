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
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import java.io.File
import kotlin.concurrent.thread

/** RetroTV's own games folder. Games usually come from a drive instead: see `volumes`. */
fun library(context: Context): File = File(context.getExternalFilesDir(null) ?: context.filesDir, "Library")

fun mayReadDrives(context: Context): Boolean =
    context.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

/** The storage the app may look for libraries on, once the user has allowed it; none before. */
fun volumes(context: Context): List<String> =
    if (!mayReadDrives(context)) emptyList()
    else volumeRoots(context.getExternalFilesDirs(null).map { it?.absolutePath }).let { it + otherMounts(File("/storage"), it) }

/**
 * What the screens show. `getting` is the console whose emulator is downloading; `libraries` are the games
 * folders found on drives; `ready` is false while the core is starting or downloading.
 */
data class HomeState(
    val systems: List<GameSystem> = emptyList(),
    val games: List<Game> = emptyList(),
    val libraries: List<String> = emptyList(),
    val getting: String? = null,
    val message: String = "Starting…",
    val ready: Boolean = false,
    /** RetroTV's own newer version, when one has been found. */
    val release: String? = null,
)

class MainActivity : ComponentActivity() {
    private val state = mutableStateOf(HomeState())
    private val look = mutableStateOf(Look.TV)
    private val allowed = mutableStateOf(false)
    private var version = ""
    /** The GameCube or Wii game chosen while Dolphin isn't installed: its screen is showing. */
    private val wanted = mutableStateOf<Game?>(null)
    /** The screen offering RetroTV's own newer version is showing. */
    private val updating = mutableStateOf(false)
    private val note = mutableStateOf("")
    private var fetching = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        look.value = savedLook(this)
        allowed.value = mayReadDrives(this)
        setContent {
            val missing = wanted.value
            val release = state.value.release
            when {
                missing != null -> GetApp(
                    dolphinOffer(state.value.systems.firstOrNull { it.id == missing.system }?.name ?: "These"), note.value,
                    { fetchAndInstall(Requests.fetch(missing.system), "Dolphin") },
                ) { wanted.value = null }
                updating.value && release != null -> GetApp(
                    updateOffer(release), note.value, { fetchAndInstall(Requests.fetchSelf(), "the update") },
                ) { updating.value = false }
                else -> App(state.value, look.value, allowed.value, ::play, ::retry, ::choose, ::allow) {
                    note.value = ""
                    updating.value = true
                }
            }
        }
        // Asked once, at first start: without it only RetroTV's own folder is read.
        if (savedInstanceState == null && !allowed.value) allow()
        thread { run() }
    }

    /** Games may have been added, or the look changed from a game's pause menu, while RetroTV was behind. */
    override fun onResume() {
        super.onResume()
        look.value = savedLook(this)
        allowed.value = mayReadDrives(this)
        refresh()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        allowed.value = mayReadDrives(this)
        refresh()
    }

    private fun refresh() {
        if (!state.value.ready) return
        thread {
            val reply = ask(Requests.state(volumes(this), playerApps(this)))
            if (reply.error == null && state.value.ready) {
                state.value = state.value.copy(systems = reply.systems, games = reply.games, libraries = reply.libraries)
            }
            // Dolphin has arrived: back to the games, where the one that was wanted now starts.
            val missing = wanted.value
            if (missing != null && reply.systems.any { it.id == missing.system && it.installed }) wanted.value = null
        }
    }

    /** Starts the core, then downloads the emulator of every console that lacks one. */
    private fun run() {
        val started = try {
            ask(
                Requests.start(
                    resources().absolutePath, cacheDir.absolutePath, filesDir.absolutePath,
                    Build.SUPPORTED_ABIS.first(), library(this).absolutePath, volumes(this), playerApps(this),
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
        version = started.version.orEmpty()
        getEmulators(started)
        update()
    }

    /** Quietly replaces emulators libretro has rebuilt. A failure is tried again at the next start. */
    private fun update() {
        val settings = getSharedPreferences("settings", MODE_PRIVATE)
        val now = System.currentTimeMillis()
        if (state.value.systems.none { it.installed } || !updateDue(settings.getLong("checked", 0), now)) return
        val reply = ask(Requests.update())
        if (reply.error != null) return
        settings.edit().putLong("checked", now).apply()
        // Remembered: the check is weekly, and the offer should stay until the update is installed.
        reply.release?.let { settings.edit().putString("release", it).apply() }
        if (state.value.ready) {
            state.value = state.value.copy(
                systems = reply.systems, games = reply.games, libraries = reply.libraries,
                release = offered(settings.getString("release", null), version),
            )
        }
    }

    private fun getEmulators(from: Reply) {
        var latest = from
        var problem: String? = null
        // Only RetroTV's own emulators: a separate app (Dolphin) is got when one of its games is chosen.
        for (system in from.systems.filter { !it.installed && it.app == null }) {
            state.value = HomeState(latest.systems, latest.games, latest.libraries, system.id, "Getting emulators…")
            val reply = ask(Requests.install(system.id))
            if (reply.error != null) problem = reply.error else latest = reply
        }
        // The user may have allowed storage, or plugged a drive in, while the emulators were downloading.
        ask(Requests.state(volumes(this), playerApps(this))).takeIf { it.error == null }?.let { latest = it }
        state.value = HomeState(
            latest.systems, latest.games, latest.libraries, null, problem ?: "Version $version", ready = true,
            release = offered(getSharedPreferences("settings", MODE_PRIVATE).getString("release", null), version),
        )
    }

    /** Tries again for the emulators that did not arrive, say because the box was offline. */
    private fun retry() {
        if (!state.value.ready) return
        state.value = state.value.copy(ready = false, message = "Getting emulators…")
        thread {
            val now = ask(Requests.state(volumes(this), playerApps(this)))
            if (now.error == null) getEmulators(now) else state.value = state.value.copy(ready = true, message = now.error)
        }
    }

    private fun choose(chosen: Look) {
        saveLook(this, chosen)
        look.value = chosen
    }

    private fun allow() = requestPermissions(arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE), 1)

    /** Downloads an installer file and hands it to Android, which asks the user. The screen has said what to press. */
    private fun fetchAndInstall(request: String, name: String) {
        if (fetching) return
        if (!mayInstall(this) && openInstallSetting(this)) return
        fetching = true
        note.value = "Downloading $name…"
        thread {
            val reply = ask(request)
            val apk = reply.apk
            note.value = when {
                reply.error != null -> reply.error
                apk == null -> Reply.BROKEN
                else -> runCatching { install(this, File(apk)) }.fold({ "" }, {
                    Log.e("RetroTV", "install failed", it)
                    "Android wouldn't install $name."
                })
            }
            fetching = false
        }
    }

    private fun play(game: Game) {
        if (game.app != null) {
            // Every disc of the game, each checked to be on storage RetroTV reads games from.
            val places = listOf(library(this)) + volumes(this).map(::File)
            val files = game.discs.ifEmpty { listOf(game.path) }.map { disc -> places.firstNotNullOfOrNull { inside(disc, it) } }
            when {
                state.value.systems.none { it.id == game.system && it.installed } -> {
                    note.value = ""
                    wanted.value = game
                }
                null in files || !playInApp(this, game, files.filterNotNull()) -> state.value = state.value.copy(message = "Dolphin couldn't start that game.")
            }
            return
        }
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

/** The home screen, or the settings screen over it. */
@Composable
fun App(
    state: HomeState, look: Look, allowed: Boolean,
    play: (Game) -> Unit, retry: () -> Unit, choose: (Look) -> Unit, allow: () -> Unit, update: () -> Unit,
) {
    var settings by remember { mutableStateOf(false) }
    if (settings) Settings(state, look, allowed, choose, allow) { settings = false }
    else Home(state, play, retry, update) { settings = true }
}

/** The remembered newer version, unless this is already it (the update was installed). */
fun offered(remembered: String?, version: String): String? = remembered?.takeIf { it.isNotEmpty() && it != version }

@Composable
fun Home(state: HomeState, play: (Game) -> Unit, retry: () -> Unit, update: () -> Unit, settings: () -> Unit) {
    val pixel = pixelFont()
    Column(
        Modifier.fillMaxSize().background(night).padding(horizontal = 64.dp, vertical = 36.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(Modifier.fillMaxWidth()) {
            Text(
                "RETROTV", color = teal, fontSize = 30.sp, fontFamily = pixel, modifier = Modifier.align(Alignment.Center),
                style = TextStyle(shadow = Shadow(color = teal, blurRadius = 24f)),
            )
            Row(Modifier.align(Alignment.CenterEnd)) {
                // Shown when an emulator did not arrive, say because the box was offline.
                if (state.ready && state.systems.any { !it.installed && it.app == null }) MenuRow("TRY AGAIN", false, family = pixel, onClick = retry)
                if (state.ready && state.release != null) MenuRow("UPDATE", false, family = pixel, onClick = update)
                MenuRow("SETTINGS", state.games.isEmpty(), family = pixel, onClick = settings)
            }
        }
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
                        color = ink, fontSize = 18.sp,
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
                        is Line.Entry -> MenuRow(line.game.name, index == first, Modifier.fillMaxWidth()) { play(line.game) }
                    }
                }
            }
        }
        Spacer(Modifier.height(16.dp))
        Text(state.message, color = lavender, fontSize = 15.sp)
    }
}

/** The look, and what RetroTV has: its emulators and the games folders it found. Back returns home. */
@Composable
fun Settings(state: HomeState, look: Look, allowed: Boolean, choose: (Look) -> Unit, allow: () -> Unit, back: () -> Unit) {
    BackHandler(onBack = back)
    val pixel = pixelFont()
    Column(Modifier.fillMaxSize().background(night).padding(horizontal = 64.dp, vertical = 36.dp)) {
        Text(
            "SETTINGS", color = teal, fontSize = 30.sp, fontFamily = pixel, modifier = Modifier.align(Alignment.CenterHorizontally),
            style = TextStyle(shadow = Shadow(color = teal, blurRadius = 24f)),
        )
        Spacer(Modifier.height(24.dp))
        Row(Modifier.weight(1f)) {
            Column(Modifier.weight(1f)) {
                Text("LOOK", color = lavender, fontSize = 13.sp, fontFamily = pixel, modifier = Modifier.padding(bottom = 8.dp))
                Look.entries.forEach { each ->
                    MenuRow((if (each == look) "● " else "○ ") + each.label, each == look, Modifier.fillMaxWidth()) { choose(each) }
                }
                Spacer(Modifier.height(12.dp))
                Text(look.about, color = ink, fontSize = 16.sp)
            }
            Spacer(Modifier.width(48.dp))
            Column(Modifier.weight(1f)) {
                Text("CONSOLES", color = teal, fontSize = 13.sp, fontFamily = pixel, modifier = Modifier.padding(bottom = 8.dp))
                state.systems.forEach { system ->
                    Text("${system.name}: ${status(system, state.getting)}", color = ink, fontSize = 16.sp, modifier = Modifier.padding(vertical = 2.dp))
                }
                Spacer(Modifier.height(24.dp))
                Text("GAMES", color = pink, fontSize = 13.sp, fontFamily = pixel, modifier = Modifier.padding(bottom = 8.dp))
                when {
                    !allowed -> {
                        Text(
                            "RetroTV isn't allowed to look on drives yet. If Allow does nothing, turn it on in the TV's " +
                                "settings: Apps, RetroTV, Permissions.",
                            color = ink, fontSize = 16.sp,
                        )
                        MenuRow("Allow", false, onClick = allow)
                    }
                    state.libraries.isEmpty() -> Text(
                        "No games folder found yet. Plug in a USB drive with a folder per console: " +
                            state.systems.joinToString(", ") { it.id } + ".",
                        color = ink, fontSize = 16.sp,
                    )
                    else -> state.libraries.forEach { Text(place(it), color = ink, fontSize = 16.sp, modifier = Modifier.padding(vertical = 2.dp)) }
                }
            }
        }
        Spacer(Modifier.height(16.dp))
        Text(state.message, color = lavender, fontSize = 15.sp)
    }
}

fun status(system: GameSystem, getting: String?): String = when {
    system.installed -> "Ready"
    system.app != null -> "Needs Dolphin, a separate app. Choose one of its games to get it."
    system.id == getting -> "Getting…"
    else -> "Not ready"
}

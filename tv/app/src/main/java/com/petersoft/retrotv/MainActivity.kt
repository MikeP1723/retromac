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
import androidx.compose.ui.graphics.Color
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

private val background = Color(0xFF14101F)
private val quiet = Color(0xFFB8B0D0)
private val highlight = Color(0xFF3A2E5C)

@Composable
fun Home(state: HomeState, play: (Game) -> Unit) {
    Column(
        Modifier.fillMaxSize().background(background).padding(horizontal = 64.dp, vertical = 40.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("RetroTV", color = Color.White, fontSize = 40.sp)
        Spacer(Modifier.height(20.dp))
        if (state.games.isEmpty()) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.Center) {
                for (system in state.systems) {
                    Row {
                        Text(system.name, color = Color.White, fontSize = 20.sp)
                        Spacer(Modifier.width(16.dp))
                        Text(status(system, state.getting), color = quiet, fontSize = 20.sp)
                    }
                }
                if (state.ready) {
                    Spacer(Modifier.height(20.dp))
                    Text("No games yet.", color = Color.White, fontSize = 20.sp)
                }
            }
        } else {
            val names = state.systems.associate { it.id to it.name }
            LazyColumn(Modifier.weight(1f).fillMaxWidth()) {
                itemsIndexed(state.games) { index, game ->
                    GameRow(game, names[game.system] ?: game.system, index == 0) { play(game) }
                }
            }
        }
        Spacer(Modifier.height(16.dp))
        Text(state.message, color = quiet, fontSize = 16.sp)
    }
}

/** One game. The first row takes the remote's focus when the list appears. */
@Composable
fun GameRow(game: Game, console: String, first: Boolean, onClick: () -> Unit) {
    var focused by remember { mutableStateOf(false) }
    val requester = remember { FocusRequester() }
    Row(
        Modifier.fillMaxWidth()
            .focusRequester(requester)
            .onFocusChanged { focused = it.isFocused }
            .background(if (focused) highlight else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(game.name, color = Color.White, fontSize = 22.sp)
        Text(console, color = quiet, fontSize = 18.sp)
    }
    if (first) LaunchedEffect(Unit) { requester.requestFocus() }
}

fun status(system: GameSystem, getting: String?): String = when {
    system.installed -> "Ready"
    system.id == getting -> "Getting…"
    else -> "Not ready"
}

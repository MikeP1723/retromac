// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import android.os.Build
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import java.io.File
import kotlin.concurrent.thread

/** What the home screen shows. `getting` is the console whose emulator is downloading. */
data class HomeState(
    val systems: List<GameSystem> = emptyList(),
    val getting: String? = null,
    val message: String = "Starting…",
)

class MainActivity : ComponentActivity() {
    private val state = mutableStateOf(HomeState())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { Home(state.value) }
        thread { run() }
    }

    /** Starts the core, then downloads the emulator of every console that lacks one. */
    private fun run() {
        val started = try {
            ask(Requests.start(resources().absolutePath, cacheDir.absolutePath, filesDir.absolutePath, Build.SUPPORTED_ABIS.first()))
        } catch (error: UnsatisfiedLinkError) {
            Log.e("RetroTV", "core missing", error)
            state.value = HomeState(message = "This copy of RetroTV is incomplete. Install it again.")
            return
        }
        if (started.error != null) {
            state.value = HomeState(message = started.error)
            return
        }
        var systems = started.systems
        var problem: String? = null
        for (system in systems.filter { !it.installed }) {
            state.value = HomeState(systems, system.id, "Getting emulators…")
            val reply = ask(Requests.install(system.id))
            if (reply.error != null) problem = reply.error else systems = reply.systems
        }
        state.value = HomeState(systems, null, problem ?: "Version ${started.version}")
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

@Composable
fun Home(state: HomeState) {
    Column(
        Modifier.fillMaxSize().background(Color(0xFF14101F)),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("RetroTV", color = Color.White, fontSize = 48.sp)
        Spacer(Modifier.height(24.dp))
        for (system in state.systems) {
            Row {
                Text(system.name, color = Color.White, fontSize = 20.sp)
                Spacer(Modifier.width(16.dp))
                Text(status(system, state.getting), color = Color(0xFFB8B0D0), fontSize = 20.sp)
            }
        }
        Spacer(Modifier.height(24.dp))
        Text(state.message, color = Color(0xFFB8B0D0), fontSize = 18.sp)
    }
}

fun status(system: GameSystem, getting: String?): String = when {
    system.installed -> "Ready"
    system.id == getting -> "Getting…"
    else -> "Not ready"
}

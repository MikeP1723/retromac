// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import java.io.File
import kotlin.concurrent.thread

class MainActivity : ComponentActivity() {
    private val status = mutableStateOf("Starting…")

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { Home(status.value) }
        thread { status.value = start() }
    }

    /** Copies the core's data files out of the APK, where it cannot read them, and starts it. */
    private fun start(): String {
        val resources = File(filesDir, "resources").apply { mkdirs() }
        for (name in assets.list("").orEmpty().filter { '.' in it }) {
            runCatching {
                assets.open(name).use { input -> File(resources, name).outputStream().use { input.copyTo(it) } }
            }
        }
        val reply = try {
            Core.handle(About.request(resources.absolutePath, cacheDir.absolutePath))
        } catch (error: UnsatisfiedLinkError) {
            Log.e("RetroTV", "core missing", error)
            return "This copy of RetroTV is incomplete. Install it again."
        }
        Log.i("RetroTV", "core $reply")
        val about = About.parse(reply) ?: return "RetroTV could not start."
        return "Version ${about.version}"
    }
}

@Composable
fun Home(status: String) {
    Column(
        Modifier.fillMaxSize().background(Color(0xFF14101F)),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("RetroTV", color = Color.White, fontSize = 48.sp)
        Text(status, color = Color(0xFFB8B0D0), fontSize = 18.sp)
    }
}

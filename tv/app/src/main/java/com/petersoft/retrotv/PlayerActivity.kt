// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import android.os.Bundle
import android.util.Log
import android.view.KeyEvent
import android.view.ViewGroup
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.addCallback
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.lifecycleScope
import com.swordfish.libretrodroid.GLRetroView
import com.swordfish.libretrodroid.GLRetroViewData
import com.swordfish.libretrodroid.ShaderConfig
import androidx.tv.material3.Text
import java.io.File
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** Where one game's progress is kept: its battery save, and the one state the pause menu saves and loads. */
class SaveFiles(folder: File, system: String, game: String) {
    private val base = File(File(folder, system), File(game).nameWithoutExtension)
    val battery = File(base.path + ".srm")
    val state = File(base.path + ".state")
}

/** The pause menu while it is open: its lines, and the one the remote is on. */
data class Pause(val choices: List<String>, val selected: Int = 0)

const val LOOK = "Look: "

/** Load is offered once the game has a saved state. The look line changes the look without leaving the menu. */
fun pauseChoices(saved: Boolean, look: Look): List<String> =
    listOfNotNull("Resume", "Save", "Load".takeIf { saved }, LOOK + look.label, "Quit")

/** The line the remote lands on after one press up (-1) or down (1): it stops at the ends. */
fun step(selected: Int, count: Int, by: Int): Int = (selected + by).coerceIn(0, count - 1)

fun shaderFor(look: Look): ShaderConfig = when (look) {
    Look.TV -> ShaderConfig.CRT
    Look.SHARP -> ShaderConfig.Sharp
    Look.SMOOTH -> ShaderConfig.Default
}

/**
 * Plays one game with one libretro core, full screen. The view reads the controllers itself. Back (or a
 * controller's home button) opens the pause menu, which is drawn over the game and takes the keys itself:
 * the game's view keeps the focus throughout.
 */
class PlayerActivity : ComponentActivity() {
    private var view: GLRetroView? = null
    private lateinit var saves: SaveFiles
    /** True once the game has drawn a frame: before that there is nothing to save. */
    private var running = false
    private val menu = mutableStateOf<Pause?>(null)
    /** The key that went down while the menu was open: a release without it belongs to the game. */
    private var pressed = 0
    private var look = Look.TV
    private var drawn = Look.TV

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val core = inside(intent.getStringExtra(CORE), File(filesDir, "retrotv"))
        val name = intent.getStringExtra(GAME)
        val game = (listOf(library(this)) + volumes(this).map(::File)).firstNotNullOfOrNull { inside(name, it) }
        val system = intent.getStringExtra(SYSTEM)?.takeIf { name -> name.all { it.isLetterOrDigit() } }
        if (core == null || game == null || system.isNullOrEmpty()) {
            finish()
            return
        }
        look = savedLook(this)
        drawn = look
        saves = SaveFiles(File(filesDir, "saves"), system, game)
        saves.battery.parentFile?.mkdirs()
        val data = GLRetroViewData(this).apply {
            coreFilePath = core
            gameFilePath = game
            systemDirectory = File(filesDir, "system").apply { mkdirs() }.absolutePath
            savesDirectory = saves.battery.parentFile!!.absolutePath
            saveRAMState = saves.battery.takeIf { it.exists() }?.readBytes()
            shader = shaderFor(look)
        }
        val view = GLRetroView(this, data)
        this.view = view
        lifecycle.addObserver(view)
        view.isFocusable = true
        view.isFocusableInTouchMode = true
        setContentView(view)
        addContentView(
            ComposeView(this).apply { setContent { PauseMenu(menu.value) } },
            ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT),
        )
        view.requestFocus()
        Log.i("RetroTV", "playing $game")
        lifecycleScope.launch {
            view.getGLRetroEvents().first { it is GLRetroView.GLRetroEvents.FrameRendered }
            running = true
        }
        lifecycleScope.launch {
            view.getGLRetroErrors().collect { code ->
                Log.e("RetroTV", "player error $code")
                Toast.makeText(this@PlayerActivity, "This game couldn't start.", Toast.LENGTH_LONG).show()
                finish()
            }
        }
        onBackPressedDispatcher.addCallback(this) { if (menu.value == null) pause() else resume() }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode == KeyEvent.KEYCODE_BUTTON_MODE) {
            if (event.action == KeyEvent.ACTION_UP) { if (menu.value == null) pause() else resume() }
            return true
        }
        val open = menu.value ?: return super.dispatchKeyEvent(event)
        val move = when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_UP -> -1
            KeyEvent.KEYCODE_DPAD_DOWN -> 1
            else -> 0
        }
        val select = event.keyCode in SELECT
        val leave = event.keyCode == KeyEvent.KEYCODE_BUTTON_B
        if (move == 0 && !select && !leave) return super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_DOWN) {
            pressed = event.keyCode
            if (move != 0) menu.value = open.copy(selected = step(open.selected, open.choices.size, move))
        } else if (event.action == KeyEvent.ACTION_UP && pressed == event.keyCode) {
            pressed = 0
            if (select) chose(open.choices[open.selected]) else if (leave) resume()
        }
        return true
    }

    /** A game's own saves (its cartridge battery or memory card) are written whenever RetroTV is left. */
    override fun onPause() {
        keepBattery()
        super.onPause()
    }

    private fun keepBattery() {
        val view = view ?: return
        if (!running) return
        runCatching {
            val bytes = view.serializeSRAM()
            if (bytes.isNotEmpty()) saves.battery.writeBytes(bytes)
        }.onFailure { Log.e("RetroTV", "battery save failed", it) }
    }

    private fun pause() {
        val view = view ?: return finish()
        if (menu.value != null) return
        view.onPause()
        pressed = 0
        menu.value = Pause(pauseChoices(saves.state.exists(), look))
    }

    private fun resume() {
        menu.value = null
        val view = view ?: return
        view.onResume()
        if (drawn != look) {
            view.shader = shaderFor(look)
            drawn = look
        }
    }

    private fun chose(choice: String) {
        val view = view ?: return
        if (choice.startsWith(LOOK)) {
            // Stays paused, so each press shows the next look's name; the picture changes on resume.
            look = look.next()
            saveLook(this, look)
            menu.value = menu.value?.copy(choices = pauseChoices(saves.state.exists(), look))
            return
        }
        // The game runs again first: saving and loading happen on its own thread.
        resume()
        when (choice) {
            "Save" -> say(
                runCatching { saves.state.writeBytes(view.serializeState()) }
                    .fold({ "Saved." }, { "Couldn't save." }),
            )
            "Load" -> say(
                if (runCatching { view.unserializeState(saves.state.readBytes()) }.getOrDefault(false)) "Loaded." else "Couldn't load.",
            )
            "Quit" -> finish()
        }
    }

    private fun say(text: String) {
        Log.i("RetroTV", "player $text")
        Toast.makeText(this, text, Toast.LENGTH_SHORT).show()
    }

    companion object {
        const val CORE = "core"
        const val GAME = "game"
        const val SYSTEM = "system"
        val SELECT = setOf(
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER, KeyEvent.KEYCODE_BUTTON_A,
        )
    }
}

/** The pause menu, in the Arcade Night look, over the stopped game. Draws nothing while the game runs. */
@Composable
fun PauseMenu(pause: Pause?) {
    if (pause == null) return
    Box(Modifier.fillMaxSize().background(Color(0xB308061A)), contentAlignment = Alignment.Center) {
        Column(
            Modifier.width(380.dp).background(panel).border(2.dp, lavender).padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text("PAUSED", color = teal, fontSize = 18.sp, fontFamily = pixelFont())
            Spacer(Modifier.height(16.dp))
            pause.choices.forEachIndexed { index, choice ->
                val on = index == pause.selected
                Text(
                    choice, color = if (on) Color.White else ink, fontSize = 20.sp,
                    modifier = Modifier.fillMaxWidth()
                        .background(if (on) raised else Color.Transparent)
                        .border(2.dp, if (on) teal else Color.Transparent)
                        .padding(horizontal = 20.dp, vertical = 10.dp),
                )
            }
        }
    }
}

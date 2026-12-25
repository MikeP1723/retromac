// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import android.app.AlertDialog
import android.os.Bundle
import android.util.Log
import android.view.KeyEvent
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.addCallback
import androidx.lifecycle.lifecycleScope
import com.swordfish.libretrodroid.GLRetroView
import com.swordfish.libretrodroid.GLRetroViewData
import java.io.File
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** Where one game's progress is kept: its battery save, and the one state the pause menu saves and loads. */
class SaveFiles(folder: File, system: String, game: String) {
    private val base = File(File(folder, system), File(game).nameWithoutExtension)
    val battery = File(base.path + ".srm")
    val state = File(base.path + ".state")
}

/**
 * Plays one game with one libretro core, full screen. The view reads the controllers itself. Back (or a
 * controller's home button) opens the pause menu.
 */
class PlayerActivity : ComponentActivity() {
    private var view: GLRetroView? = null
    private lateinit var saves: SaveFiles
    /** True once the game has drawn a frame: before that there is nothing to save. */
    private var running = false
    private var menu: AlertDialog? = null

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
        saves = SaveFiles(File(filesDir, "saves"), system, game)
        saves.battery.parentFile?.mkdirs()
        val data = GLRetroViewData(this).apply {
            coreFilePath = core
            gameFilePath = game
            systemDirectory = File(filesDir, "system").apply { mkdirs() }.absolutePath
            savesDirectory = saves.battery.parentFile!!.absolutePath
            saveRAMState = saves.battery.takeIf { it.exists() }?.readBytes()
        }
        val view = GLRetroView(this, data)
        this.view = view
        lifecycle.addObserver(view)
        view.isFocusable = true
        view.isFocusableInTouchMode = true
        setContentView(view)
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
        onBackPressedDispatcher.addCallback(this) { pause() }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode == KeyEvent.KEYCODE_BUTTON_MODE) {
            if (event.action == KeyEvent.ACTION_UP) pause()
            return true
        }
        return super.dispatchKeyEvent(event)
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
        if (menu != null) return
        view.onPause()
        val choices = listOfNotNull("Resume", "Save", "Load".takeIf { saves.state.exists() }, "Quit")
        menu = AlertDialog.Builder(this)
            .setItems(choices.toTypedArray()) { _, index -> chose(choices[index]) }
            .setOnCancelListener { resume() }
            .show()
    }

    private fun resume() {
        menu = null
        view?.onResume()
    }

    private fun chose(choice: String) {
        val view = view ?: return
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
    }
}

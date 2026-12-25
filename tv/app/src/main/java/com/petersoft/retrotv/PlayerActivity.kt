// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import android.os.Bundle
import android.util.Log
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.lifecycle.lifecycleScope
import com.swordfish.libretrodroid.GLRetroView
import com.swordfish.libretrodroid.GLRetroViewData
import java.io.File
import kotlinx.coroutines.launch

/** Plays one game with one libretro core, full screen. The view reads the controllers itself; Back leaves. */
class PlayerActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val core = inside(intent.getStringExtra(CORE), File(filesDir, "retrotv"))
        val game = inside(intent.getStringExtra(GAME), library(this))
        if (core == null || game == null) {
            finish()
            return
        }
        val data = GLRetroViewData(this).apply {
            coreFilePath = core
            gameFilePath = game
            systemDirectory = File(filesDir, "system").apply { mkdirs() }.absolutePath
            savesDirectory = File(filesDir, "saves").apply { mkdirs() }.absolutePath
        }
        val view = GLRetroView(this, data)
        lifecycle.addObserver(view)
        view.isFocusable = true
        view.isFocusableInTouchMode = true
        setContentView(view)
        view.requestFocus()
        Log.i("RetroTV", "playing $game")
        lifecycleScope.launch {
            view.getGLRetroErrors().collect { code ->
                Log.e("RetroTV", "player error $code")
                Toast.makeText(this@PlayerActivity, "This game couldn't start.", Toast.LENGTH_LONG).show()
                finish()
            }
        }
    }

    companion object {
        const val CORE = "core"
        const val GAME = "game"
    }
}

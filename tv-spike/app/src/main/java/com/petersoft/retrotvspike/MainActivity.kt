// SPDX-License-Identifier: GPL-3.0-or-later
// SPIKE, for CI emulators only. `am start -n com.petersoft.retrotvspike/.MainActivity --es mode play|swift|install`
// The mode is the only thing taken from the caller: the core name and the install address are fixed.
package com.petersoft.retrotvspike

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import android.widget.TextView
import androidx.activity.ComponentActivity
import com.swordfish.libretrodroid.GLRetroView
import com.swordfish.libretrodroid.GLRetroViewData
import java.io.File
import java.net.URL
import java.util.zip.ZipInputStream
import kotlin.concurrent.thread

const val TAG = "SPIKE"

object Core {
    external fun handle(request: String): String
}

class MainActivity : ComponentActivity() {
    private lateinit var status: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        status = TextView(this).apply { textSize = 22f; setPadding(48, 48, 48, 48) }
        setContentView(status)
        run(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        run(intent)
    }

    private fun say(text: String) {
        Log.i(TAG, text)
        runOnUiThread { status.text = text }
    }

    private fun run(intent: Intent) {
        val mode = intent.getStringExtra("mode") ?: "idle"
        say("mode $mode, abis ${Build.SUPPORTED_ABIS.joinToString()}, sdk ${Build.VERSION.SDK_INT}")
        thread {
            try {
                when (mode) {
                    "play" -> play("fceumm")
                    "swift" -> swift()
                    "install" -> install("http://127.0.0.1:8000/dummy.apk")
                }
            } catch (problem: Throwable) {
                say("FAILED $mode: $problem")
                Log.e(TAG, "failed", problem)
            }
        }
    }

    /// Downloads a core from libretro at runtime into private storage and runs a game with it.
    private fun play(core: String) {
        val abi = Build.SUPPORTED_ABIS.first()
        val name = "${core}_libretro_android.so"
        val file = File(filesDir, "cores/$name")
        if (!file.exists()) {
            file.parentFile!!.mkdirs()
            say("downloading $name for $abi")
            ZipInputStream(URL("https://buildbot.libretro.com/nightly/android/latest/$abi/$name.zip").openStream()).use { zip ->
                var entry = zip.nextEntry
                while (entry != null && entry.name != name) entry = zip.nextEntry
                checkNotNull(entry) { "no $name in the download" }
                file.outputStream().use { zip.copyTo(it) }
            }
        }
        say("core downloaded: ${file.length()} bytes at ${file.absolutePath}")
        val rom = File(filesDir, "green.nes")
        assets.open("green.nes").use { input -> rom.outputStream().use { input.copyTo(it) } }
        runOnUiThread {
            val data = GLRetroViewData(this).apply {
                coreFilePath = file.absolutePath
                gameFilePath = rom.absolutePath
            }
            val view = GLRetroView(this, data)
            lifecycle.addObserver(view)
            setContentView(view)
            Log.i(TAG, "player view attached")
        }
    }

    /// Calls the shared Swift core, loaded as a native library.
    private fun swift() {
        System.loadLibrary("RetroTVCore")
        val manifest = assets.open("manifest.json").bufferedReader().readText()
        val resources = File(filesDir, "resources").apply { mkdirs() }
        for (name in assets.list("resources").orEmpty()) {
            assets.open("resources/$name").use { input -> File(resources, name).outputStream().use { input.copyTo(it) } }
        }
        val request = org.json.JSONObject()
            .put("tmp", cacheDir.absolutePath)
            .put("resources", resources.absolutePath)
            .put("manifest", manifest)
            .put("url", "https://buildbot.libretro.com/nightly/android/latest/${Build.SUPPORTED_ABIS.first()}/.index-extended")
        say("swift says: " + Core.handle(request.toString()))
    }

    /// Downloads an APK and hands it to Android to install.
    private fun install(address: String) {
        if (!packageManager.canRequestPackageInstalls()) {
            say("install: not yet allowed to install apps; opening the setting")
            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
            return
        }
        val apk = File(cacheDir, "download.apk")
        URL(address).openStream().use { input -> apk.outputStream().use { input.copyTo(it) } }
        say("install: downloaded ${apk.length()} bytes")
        val installer = packageManager.packageInstaller
        val id = installer.createSession(PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL))
        installer.openSession(id).use { session ->
            session.openWrite("apk", 0, apk.length()).use { out ->
                apk.inputStream().use { it.copyTo(out) }
                session.fsync(out)
            }
            val done = PendingIntent.getBroadcast(this, id, Intent(this, InstallReceiver::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE)
            session.commit(done.intentSender)
        }
        say("install: handed to Android")
    }
}

class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -99)
        Log.i(TAG, "install status $status ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            @Suppress("DEPRECATION")
            val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)!!
            context.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import android.util.Log
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import androidx.tv.material3.Text
import java.io.File

// GameCube and Wii games are played by Dolphin, a separate app. RetroTV can't install it silently or write
// its settings: it downloads Dolphin's own installer file, Android asks the user, and each game is handed
// over when chosen.

/** The player apps on the box that RetroTV hands games to. */
fun playerApps(context: Context): List<String> =
    listOf(DOLPHIN).filter { name -> runCatching { context.packageManager.getPackageInfo(name, 0) }.isSuccess }

/** False until the user has switched RetroTV on under Android's "Install unknown apps". */
fun mayInstall(context: Context): Boolean = context.packageManager.canRequestPackageInstalls()

/** Opens Android's "Install unknown apps" switch for RetroTV. False if this box has no such screen. */
fun openInstallSetting(context: Context): Boolean = runCatching {
    context.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}")))
}.isSuccess

/** Hands a downloaded installer file to Android, which then asks the user whether to install it. */
fun install(context: Context, apk: File) {
    val installer = context.packageManager.packageInstaller
    val id = installer.createSession(PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL))
    installer.openSession(id).use { session ->
        session.openWrite("apk", 0, apk.length()).use { out ->
            apk.inputStream().use { it.copyTo(out) }
            session.fsync(out)
        }
        val done = PendingIntent.getBroadcast(
            context, id, Intent(context, InstallReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
        )
        session.commit(done.intentSender)
    }
}

/** Android's answers about an install: first that it needs the user, which opens its question. */
class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -99)
        Log.i("RetroTV", "install status $status ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}")
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            @Suppress("DEPRECATION")
            val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
            context.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }
}

/**
 * Starts `game` in the app that plays it. The game is lent as a content address with leave to read it:
 * Dolphin may not open files on a drive by path. It goes in the intent's clip, which Dolphin looks at
 * first, so the intent itself stays the plain "open this app" one. False if the app would not start.
 */
fun playInApp(context: Context, game: Game, files: List<String>): Boolean = runCatching {
    val app = game.app ?: return false
    val manager = context.packageManager
    val open = (if (manager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)) manager.getLeanbackLaunchIntentForPackage(app) else null)
        ?: manager.getLaunchIntentForPackage(app) ?: return false
    val uris = files.map { FileProvider.getUriForFile(context, "${context.packageName}.games", File(it)) }
    // A fresh start every time: Dolphin reads the game only as its first screen is created.
    open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
    // Dolphin starts the first and keeps the rest for when the game asks for its next disc.
    open.clipData = ClipData.newRawUri(game.name, uris.first()).apply { uris.drop(1).forEach { addItem(ClipData.Item(it)) } }
    Log.i("RetroTV", "handing ${files.joinToString(", ")} to $app")
    context.startActivity(open)
}.onFailure { Log.e("RetroTV", "could not start the app", it) }.isSuccess

/** What the install screen says: for Dolphin, or for RetroTV's own newer version. */
data class InstallOffer(val title: String, val about: String, val button: String, val steps: List<String>)

fun dolphinOffer(console: String) = InstallOffer(
    "DOLPHIN",
    "$console games are played by Dolphin, a separate free app. RetroTV downloads it from dolphin-emu.org " +
        "and Android installs it. Android will ask you two things:",
    "Get Dolphin",
    // Dolphin swaps discs itself only with this switched on, and only Dolphin can switch it.
    installSteps("Get Dolphin", "Done") + "For games on more than one disc: in Dolphin, open Settings, Config, General and " +
        "switch on \"Change Discs Automatically\".",
)

fun updateOffer(version: String) = InstallOffer(
    "UPDATE",
    "RetroTV $version is ready. RetroTV downloads it and Android installs it over this one. Your games, saves " +
        "and settings stay. Android will ask you two things:",
    "Update RetroTV", installSteps("Update RetroTV", "Open"),
)

/** Shown before Android's own install questions: what will happen, then a go-ahead. */
@Composable
fun GetApp(offer: InstallOffer, note: String, get: () -> Unit, back: () -> Unit) {
    BackHandler(onBack = back)
    val pixel = pixelFont()
    Column(Modifier.fillMaxSize().background(night).padding(horizontal = 96.dp, vertical = 36.dp)) {
        Text(
            offer.title, color = teal, fontSize = 30.sp, fontFamily = pixel, modifier = Modifier.align(Alignment.CenterHorizontally),
            style = TextStyle(shadow = Shadow(color = teal, blurRadius = 24f)),
        )
        Spacer(Modifier.height(24.dp))
        Text(offer.about, color = ink, fontSize = 18.sp)
        Spacer(Modifier.height(12.dp))
        for (step in offer.steps) Text(step, color = ink, fontSize = 18.sp, modifier = Modifier.padding(vertical = 4.dp))
        Spacer(Modifier.height(20.dp))
        MenuRow(offer.button, true, onClick = get)
        Spacer(Modifier.weight(1f))
        Text(note, color = lavender, fontSize = 15.sp)
    }
}

/** What Android asks during an install, found by trying it on Android TV 11: its Install button is not the one in focus. */
fun installSteps(button: String, last: String) = listOf(
    "1. The first time: \"Install unknown apps\". Switch RetroTV on, press Back, then choose $button again.",
    "2. \"Do you want to install this app?\" Press Right, then Select, to choose Install.",
    "3. When it says the app is installed, choose $last.",
)

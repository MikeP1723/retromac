// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import org.json.JSONArray
import org.json.JSONObject

/** The shared Swift core (Sources/RetroTVCore), loaded as a native library: one JSON request in, one reply out. */
object Core {
    init { System.loadLibrary("RetroTVCore") }
    external fun handle(request: String): String
}

/** A console RetroTV can play. `core` is its emulator's file once downloaded. */
data class GameSystem(val id: String, val name: String, val installed: Boolean, val core: String?)

/** A game in the library, with the emulator file that plays it. */
data class Game(val system: String, val name: String, val path: String, val core: String)

/** The core's answer: the consoles and games, or what to tell the user. */
data class Reply(
    val systems: List<GameSystem>,
    val version: String?,
    val error: String?,
    val games: List<Game> = emptyList(),
    /** The games folders found on drives. */
    val libraries: List<String> = emptyList(),
) {
    companion object {
        const val BROKEN = "RetroTV could not start."

        fun parse(text: String): Reply = runCatching {
            val json = JSONObject(text)
            if (!json.optBoolean("ok")) return@runCatching Reply(emptyList(), null, json.optString("error", BROKEN))
            val list = json.getJSONArray("systems")
            val systems = (0 until list.length()).map { index ->
                val system = list.getJSONObject(index)
                GameSystem(
                    system.getString("id"), system.getString("name"), system.getBoolean("installed"),
                    if (system.has("core")) system.getString("core") else null,
                )
            }
            val found = json.optJSONArray("games")
            val games = (0 until (found?.length() ?: 0)).map { index ->
                val game = found!!.getJSONObject(index)
                Game(game.getString("system"), game.getString("name"), game.getString("path"), game.getString("core"))
            }
            val folders = json.optJSONArray("libraries")
            val libraries = (0 until (folders?.length() ?: 0)).map { folders!!.getString(it) }
            Reply(systems, if (json.has("version")) json.getString("version") else null, null, games, libraries)
        }.getOrElse { Reply(emptyList(), null, BROKEN) }
    }
}

object Requests {
    fun start(resources: String, tmp: String, home: String, abi: String, library: String, volumes: List<String>): String =
        JSONObject().put("method", "start").put("resources", resources).put("tmp", tmp)
            .put("home", home).put("abi", abi).put("library", library).put("volumes", JSONArray(volumes)).toString()

    /** `volumes` is what is plugged in now: drives come and go. */
    fun state(volumes: List<String>): String =
        JSONObject().put("method", "state").put("volumes", JSONArray(volumes)).toString()

    /** Fetches again the emulators libretro has rebuilt. */
    fun update(): String = JSONObject().put("method", "update").toString()

    fun install(system: String): String = JSONObject().put("method", "install").put("system", system).toString()
}

const val WEEK = 7L * 24 * 60 * 60 * 1000

/** Newer emulators are looked for once a week (times in milliseconds), and again if the clock went backwards. */
fun updateDue(last: Long, now: Long): Boolean = now - last >= WEEK || now < last

/**
 * The top of each storage volume, from the app's own folder on each (`<volume>/Android/data/<app>/files`):
 * the box's shared storage first, then USB drives.
 */
fun volumeRoots(appFolders: List<String?>): List<String> =
    appFolders.filterNotNull().mapNotNull { path ->
        path.indexOf("/Android/data/").takeIf { it > 0 }?.let { path.substring(0, it) }
    }.distinct()

/**
 * Other places storage is mounted: what is directly under /storage, and one level below that. Some boxes
 * (the Shield, with its own "network storage" setting) mount a network share there as server, then share,
 * without listing it as a volume. `known` are volumes already found; Android's own entries are skipped.
 */
fun otherMounts(storage: java.io.File, known: List<String>): List<String> {
    val tops = storage.listFiles().orEmpty()
        .filter { it.isDirectory && it.name !in setOf("emulated", "self") && it.path !in known }
        .sortedBy { it.name }
    return tops.flatMap { top ->
        listOf(top.path) + top.listFiles().orEmpty().filter { it.isDirectory && !it.name.startsWith(".") }.sortedBy { it.name }.map { it.path }
    }
}

/** `path` if it names something inside `folder`, else null: the player opens nothing from elsewhere. */
fun inside(path: String?, folder: java.io.File?): String? {
    if (path == null || folder == null) return null
    val file = java.io.File(path).canonicalFile
    return if (file.path.startsWith(folder.canonicalPath + java.io.File.separator)) file.path else null
}

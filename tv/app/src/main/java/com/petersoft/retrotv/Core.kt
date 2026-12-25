// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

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
            Reply(systems, if (json.has("version")) json.getString("version") else null, null, games)
        }.getOrElse { Reply(emptyList(), null, BROKEN) }
    }
}

object Requests {
    fun start(resources: String, tmp: String, home: String, abi: String, library: String): String =
        JSONObject().put("method", "start").put("resources", resources).put("tmp", tmp)
            .put("home", home).put("abi", abi).put("library", library).toString()

    fun state(): String = JSONObject().put("method", "state").toString()

    fun install(system: String): String = JSONObject().put("method", "install").put("system", system).toString()
}

/** `path` if it names something inside `folder`, else null: the player opens nothing from elsewhere. */
fun inside(path: String?, folder: java.io.File?): String? {
    if (path == null || folder == null) return null
    val file = java.io.File(path).canonicalFile
    return if (file.path.startsWith(folder.canonicalPath + java.io.File.separator)) file.path else null
}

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

/** The core's answer: the consoles, or what to tell the user. */
data class Reply(val systems: List<GameSystem>, val version: String?, val error: String?) {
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
            Reply(systems, if (json.has("version")) json.getString("version") else null, null)
        }.getOrElse { Reply(emptyList(), null, BROKEN) }
    }
}

object Requests {
    fun start(resources: String, tmp: String, home: String, abi: String): String =
        JSONObject().put("method", "start").put("resources", resources).put("tmp", tmp)
            .put("home", home).put("abi", abi).toString()

    fun install(system: String): String = JSONObject().put("method", "install").put("system", system).toString()
}

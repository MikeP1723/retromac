// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import org.json.JSONObject

/** The shared Swift core (Sources/RetroTVCore), loaded as a native library: one JSON request in, one reply out. */
object Core {
    init { System.loadLibrary("RetroTVCore") }
    external fun handle(request: String): String
}

/** What the core says about itself when started. */
data class About(val version: String, val rules: Boolean) {
    companion object {
        /** Null when the reply is not a successful `start` reply. */
        fun parse(reply: String): About? = runCatching {
            val json = JSONObject(reply)
            if (json.optBoolean("ok")) About(json.getString("version"), json.optBoolean("rules")) else null
        }.getOrNull()

        fun request(resources: String, tmp: String): String =
            JSONObject().put("method", "start").put("resources", resources).put("tmp", tmp).toString()
    }
}

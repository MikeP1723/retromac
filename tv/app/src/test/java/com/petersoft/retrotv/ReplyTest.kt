// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

class ReplyTest {
    private val nes = """{"id":"nes","name":"Nintendo Entertainment System","installed":true,"core":"/data/cores/mesen.so"}"""
    private val snes = """{"id":"snes","name":"Super Nintendo","installed":false}"""

    @Test fun readsTheConsoles() {
        val reply = Reply.parse("""{"ok":true,"version":"0.11.0","systems":[$nes,$snes]}""")
        assertEquals("0.11.0", reply.version)
        assertEquals(null, reply.error)
        assertEquals(
            listOf(
                GameSystem("nes", "Nintendo Entertainment System", true, "/data/cores/mesen.so"),
                GameSystem("snes", "Super Nintendo", false, null),
            ),
            reply.systems,
        )
    }

    @Test fun aRefusalCarriesTheCoresWords() {
        val reply = Reply.parse("""{"ok":false,"error":"RetroTV needs a 64-bit TV box. This one is 32-bit."}""")
        assertEquals("RetroTV needs a 64-bit TV box. This one is 32-bit.", reply.error)
        assertEquals(emptyList<GameSystem>(), reply.systems)
    }

    @Test fun aBrokenReplyIsAProblemNotACrash() {
        assertEquals(Reply.BROKEN, Reply.parse("not json").error)
        assertEquals(Reply.BROKEN, Reply.parse("""{"ok":true}""").error)
        assertEquals(Reply.BROKEN, Reply.parse("""{"ok":false}""").error)
    }

    @Test fun statusWordsFollowTheDownload() {
        val waiting = GameSystem("snes", "Super Nintendo", false, null)
        assertEquals("Ready", status(waiting.copy(installed = true), "snes"))
        assertEquals("Getting…", status(waiting, "snes"))
        assertEquals("Not ready", status(waiting, "nes"))
    }

    @Test fun requestsNameWhatTheCoreNeeds() {
        val start = JSONObject(Requests.start("/r", "/t", "/h", "arm64-v8a"))
        assertEquals(listOf("start", "/r", "/t", "/h", "arm64-v8a"), listOf("method", "resources", "tmp", "home", "abi").map(start::getString))
        assertEquals("genesis", JSONObject(Requests.install("genesis")).getString("system"))
    }
}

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
        val start = JSONObject(Requests.start("/r", "/t", "/h", "arm64-v8a", "/l", listOf("/storage/emulated/0", "/storage/1A2B-3C4D")))
        assertEquals(
            listOf("start", "/r", "/t", "/h", "arm64-v8a", "/l"),
            listOf("method", "resources", "tmp", "home", "abi", "library").map(start::getString),
        )
        assertEquals("/storage/1A2B-3C4D", start.getJSONArray("volumes").getString(1))
        val state = JSONObject(Requests.state(emptyList()))
        assertEquals("state", state.getString("method"))
        assertEquals(0, state.getJSONArray("volumes").length())
        assertEquals("genesis", JSONObject(Requests.install("genesis")).getString("system"))
    }

    @Test fun readsTheGames() {
        val game = """{"system":"nes","name":"Zelda","path":"/l/nes/Zelda.nes","core":"/c/mesen.so"}"""
        val reply = Reply.parse("""{"ok":true,"systems":[$nes],"games":[$game]}""")
        assertEquals(listOf(Game("nes", "Zelda", "/l/nes/Zelda.nes", "/c/mesen.so")), reply.games)
        assertEquals(emptyList<Game>(), Reply.parse("""{"ok":true,"systems":[$nes]}""").games)
    }

    @Test fun thePlayerOpensNothingOutsideItsFolders() {
        val folder = java.io.File("/data/library")
        assertEquals("/data/library/nes/Zelda.nes", inside("/data/library/nes/Zelda.nes", folder))
        assertEquals(null, inside("/data/library/../secrets/key", folder))
        assertEquals(null, inside("/data/library-other/game.nes", folder))
        assertEquals(null, inside("/data/library", folder))
        assertEquals(null, inside(null, folder))
        assertEquals(null, inside("/data/library/nes/Zelda.nes", null))
    }

    @Test fun aGamesSavesSitBesideEachOtherUnderItsConsole() {
        val saves = SaveFiles(java.io.File("/data/saves"), "psx", "/l/psx/Epic.m3u/Epic.m3u")
        assertEquals("/data/saves/psx/Epic.srm", saves.battery.path)
        assertEquals("/data/saves/psx/Epic.state", saves.state.path)
        assertEquals("/data/saves/nes/Zelda (USA).srm", SaveFiles(java.io.File("/data/saves"), "nes", "/l/nes/Zelda (USA).nes").battery.path)
    }

    @Test fun volumesAreTheTopsOfTheAppsOwnFolders() {
        assertEquals(
            listOf("/storage/emulated/0", "/storage/1A2B-3C4D"),
            volumeRoots(
                listOf(
                    "/storage/emulated/0/Android/data/com.petersoft.retrotv/files",
                    null,
                    "/storage/1A2B-3C4D/Android/data/com.petersoft.retrotv/files",
                    "/somewhere/else",
                ),
            ),
        )
    }

    @Test fun aNetworkShareTheBoxMountedIsLookedAtToo() {
        val storage = java.nio.file.Files.createTempDirectory("storage").toFile()
        for (folder in listOf("emulated/0", "self/primary", "1A2B-3C4D/Games", "NAS/media/Games", "NAS/.hidden", "NAS/backups")) {
            java.io.File(storage, folder).mkdirs()
        }
        java.io.File(storage, "stray.txt").writeText("x")
        val usb = java.io.File(storage, "1A2B-3C4D").path
        assertEquals(
            listOf("NAS", "NAS/backups", "NAS/media").map { java.io.File(storage, it).path },
            otherMounts(storage, listOf("/storage/emulated/0", usb)),
        )
        assertEquals(emptyList<String>(), otherMounts(java.io.File(storage, "missing"), emptyList()))
    }

    @Test fun gamesSitUnderTheirConsoleWhichKeepsItsColour() {
        val systems = listOf("nes", "snes", "genesis", "n64", "psx").map { GameSystem(it, it.uppercase(), true, "/c/$it.so") }
        val zelda = Game("nes", "Zelda", "/l/nes/Zelda.nes", "/c/nes.so")
        val crash = Game("psx", "Crash", "/l/psx/Crash.chd", "/c/psx.so")
        val metroid = Game("nes", "Metroid", "/l/nes/Metroid.nes", "/c/nes.so")
        assertEquals(
            listOf(Line.Heading("NES", 0), Line.Entry(metroid), Line.Entry(zelda), Line.Heading("PSX", 0), Line.Entry(crash)),
            lines(systems, listOf(metroid, zelda, crash)),
        )
        assertEquals(emptyList<Line>(), lines(systems, emptyList()))
    }

    @Test fun readsTheGamesFoldersFound() {
        val reply = Reply.parse("""{"ok":true,"systems":[$nes],"libraries":["/storage/1A2B-3C4D/Games"]}""")
        assertEquals(listOf("/storage/1A2B-3C4D/Games"), reply.libraries)
        assertEquals(emptyList<String>(), Reply.parse("""{"ok":true,"systems":[$nes]}""").libraries)
    }

    @Test fun aGamesFolderIsNamedByWhereItIs() {
        assertEquals("Drive › Games", place("/storage/1A2B-3C4D/Games"))
        assertEquals("Drive", place("/storage/1A2B-3C4D"))
        assertEquals("This box › Games", place("/storage/emulated/0/Games"))
        assertEquals("This box", place("/storage/emulated/0"))
        assertEquals("Drive › media › Games", place("/storage/NAS/media/Games"))
    }

    @Test fun theLookIsOldTVUntilAnotherIsChosen() {
        assertEquals(Look.TV, Look.named(null))
        assertEquals(Look.TV, Look.named("gone"))
        assertEquals(Look.SHARP, Look.named("SHARP"))
        assertEquals(listOf(Look.SHARP, Look.SMOOTH, Look.TV), Look.entries.map { it.next() })
    }

    @Test fun thePauseMenuOffersLoadOnlyOnceThereIsASave() {
        assertEquals(listOf("Resume", "Save", "Look: Old TV", "Quit"), pauseChoices(false, Look.TV))
        assertEquals(listOf("Resume", "Save", "Load", "Look: Sharp pixels", "Quit"), pauseChoices(true, Look.SHARP))
    }

    @Test fun thePauseMenuStopsAtItsEnds() {
        assertEquals(1, step(0, 4, 1))
        assertEquals(0, step(0, 4, -1))
        assertEquals(3, step(3, 4, 1))
        assertEquals(2, step(3, 4, -1))
    }

    @Test fun newerEmulatorsAreLookedForOnceAWeek() {
        assertEquals(true, updateDue(0, 1_800_000_000_000))
        assertEquals(false, updateDue(1_800_000_000_000, 1_800_000_000_000 + WEEK - 1))
        assertEquals(true, updateDue(1_800_000_000_000, 1_800_000_000_000 + WEEK))
        assertEquals(true, updateDue(1_800_000_000_000, 1_700_000_000_000))
        assertEquals("update", JSONObject(Requests.update()).getString("method"))
    }

    @Test fun aConsoleAnAppPlaysNamesThatApp() {
        val gc = """{"id":"gc","name":"GameCube","installed":false,"app":"org.dolphinemu.dolphinemu"}"""
        val game = """{"system":"gc","name":"Melee","path":"/storage/1A2B-3C4D/gc/Melee.rvz","app":"org.dolphinemu.dolphinemu"}"""
        val reply = Reply.parse("""{"ok":true,"systems":[$nes,$gc],"games":[$game],"apk":"/data/downloads/dolphin-2609.apk"}""")
        assertEquals(GameSystem("gc", "GameCube", false, null, DOLPHIN), reply.systems[1])
        assertEquals(listOf(Game("gc", "Melee", "/storage/1A2B-3C4D/gc/Melee.rvz", null, DOLPHIN)), reply.games)
        val set = """{"system":"gc","name":"Tales","path":"/s/gc/Tales (Disc 1).rvz","app":"$DOLPHIN","discs":["/s/gc/Tales (Disc 1).rvz","/s/gc/Tales (Disc 2).rvz"]}"""
        val discs = Reply.parse("""{"ok":true,"systems":[$nes,$gc],"games":[$set]}""").games[0].discs
        assertEquals(listOf("/s/gc/Tales (Disc 1).rvz", "/s/gc/Tales (Disc 2).rvz"), discs)
        assertEquals("/data/downloads/dolphin-2609.apk", reply.apk)
        assertEquals(null, Reply.parse("""{"ok":true,"systems":[$nes]}""").apk)
        assertEquals("Needs Dolphin, a separate app. Choose one of its games to get it.", status(reply.systems[1], null))
        assertEquals("Ready", status(reply.systems[1].copy(installed = true), null))
    }

    @Test fun requestsSayWhichPlayerAppsAreOnTheBox() {
        assertEquals(DOLPHIN, JSONObject(Requests.state(emptyList(), listOf(DOLPHIN))).getJSONArray("packages").getString(0))
        assertEquals(0, JSONObject(Requests.start("/r", "/t", "/h", "arm64-v8a", "/l", emptyList())).getJSONArray("packages").length())
        val fetch = JSONObject(Requests.fetch("wii"))
        assertEquals(listOf("fetch", "wii"), listOf("method", "system").map(fetch::getString))
    }

    @Test fun aNewerRetroTVIsOfferedUntilItIsInstalled() {
        assertEquals("0.12.0", Reply.parse("""{"ok":true,"systems":[$nes],"updated":[],"release":"0.12.0"}""").release)
        assertEquals(null, Reply.parse("""{"ok":true,"systems":[$nes],"updated":[]}""").release)
        assertEquals("0.12.0", offered("0.12.0", "0.11.0"))
        assertEquals(null, offered("0.12.0", "0.12.0"))
        assertEquals(null, offered(null, "0.11.0"))
        assertEquals("fetchSelf", JSONObject(Requests.fetchSelf()).getString("method"))
        assertEquals("Update RetroTV", updateOffer("0.12.0").button)
        assertEquals(true, updateOffer("0.12.0").steps[2].endsWith("choose Open."))
        assertEquals(true, dolphinOffer("Wii").about.startsWith("Wii games are played by Dolphin"))
        assertEquals(true, dolphinOffer("Wii").steps.last().contains("Change Discs Automatically"))
        assertEquals(3, updateOffer("0.12.0").steps.size)
    }
}

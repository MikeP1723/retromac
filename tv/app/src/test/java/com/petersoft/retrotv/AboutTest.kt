// SPDX-License-Identifier: GPL-3.0-or-later
package com.petersoft.retrotv

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AboutTest {
    @Test fun readsAStartReply() {
        assertEquals(About("0.11.0", true), About.parse("""{"ok":true,"version":"0.11.0","rules":true}"""))
    }

    @Test fun aFailedOrBrokenReplyIsNothing() {
        assertNull(About.parse("""{"ok":false,"error":"no"}"""))
        assertNull(About.parse("""{"ok":true}"""))
        assertNull(About.parse("not json"))
    }

    @Test fun theRequestNamesBothFolders() {
        val json = JSONObject(About.request("/data/resources", "/data/cache"))
        assertEquals("start", json.getString("method"))
        assertEquals("/data/resources", json.getString("resources"))
        assertEquals("/data/cache", json.getString("tmp"))
    }
}

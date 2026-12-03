package org.rsmod.content.elysium.guide

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class ElysiumGuideTest {
    @Test
    fun `greeting names the server and the player`() {
        assertEquals("Welcome to Elysium, EchoShot.", greeting("EchoShot"))
    }

    @Test
    fun `topics are offered and the last one dismisses the player`() {
        assertTrue(topics.isNotEmpty())
        assertEquals("I'm off.", topics.last())
    }

    @Test
    fun `each topic has its own reply`() {
        assertNotEquals(reply(1), reply(2))
        assertNotEquals(reply(2), reply(3))
        assertTrue(reply(1).isNotEmpty())
        assertTrue(reply(2).isNotEmpty())
        assertTrue(reply(3).isNotEmpty())
    }

    @Test
    fun `the dismissal topic replies with a farewell`() {
        assertEquals("Good luck out there.", reply(3))
    }
}

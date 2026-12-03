package org.rsmod.content.elysium.guide

import org.rsmod.api.player.dialogue.Dialogue

public const val ELYSIUM_GUIDE_NPC: String = "npc.clerk"

public fun greeting(displayName: String): String = "Welcome to Elysium, $displayName."

public val topics: List<String> =
    listOf(
        "How do I earn gold?",
        "Where do I start?",
        "I'm off.",
    )

public fun reply(topic: Int): String =
    when (topic) {
        1 -> "Hunt what you can and sell it. Fletching and fishing both pay well to start."
        2 -> "Talk to the guides around Lumbridge, then pick a skill and train it."
        else -> "Good luck out there."
    }

public suspend fun Dialogue.greet() {
    chatNpc(happy, greeting(player.displayName))
    when (
        choice3(
            topics[0],
            1,
            topics[1],
            2,
            topics[2],
            3,
        )
    ) {
        1 -> chatNpc(neutral, reply(1))
        2 -> chatNpc(neutral, reply(2))
        else -> chatPlayer(neutral, reply(3))
    }
}

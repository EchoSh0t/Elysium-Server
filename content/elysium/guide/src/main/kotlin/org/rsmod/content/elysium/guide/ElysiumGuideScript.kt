package org.rsmod.content.elysium.guide

import jakarta.inject.Inject
import org.rsmod.api.script.onOpNpc1
import org.rsmod.plugin.scripts.PluginScript
import org.rsmod.plugin.scripts.ScriptContext

public class ElysiumGuideScript @Inject constructor() : PluginScript() {
    override fun ScriptContext.startup() {
        onOpNpc1(ELYSIUM_GUIDE_NPC) { startDialogue(it.npc) { greet() } }
    }
}

plugins {
    alias(libs.plugins.manes.versions)
    alias(libs.plugins.gradle.download)
    id("kotlin-conventions")
}

allprojects {
    group = "org.rsmod"
    version = "0.0.1"
}

dependencies {
    implementation(projects.server.install)
}

tasks.register("run") {
    group = "application"
    description = "Runs the RS Mod game server"

    dependsOn(":server:app:run")
}

tasks.register("configureOsrsMcp") {
    group = "MCP"
    description =
        "Alias for :tools:osrs-mcp:configureOsrsMcp (interactive menu if -Pclient omitted; same -PdebugMcp / -PdryRun)"
    dependsOn(":tools:osrs-mcp:configureOsrsMcp")
}

tasks.register("updateOsrsMcp") {
    group = "MCP"
    description =
        "Alias for :tools:osrs-mcp:updateOsrsMcp (rebuild install layout + refresh MCP client configs)."
    dependsOn(":tools:osrs-mcp:updateOsrsMcp")
}

tasks.register("removeOsrsMcp") {
    group = "MCP"
    description =
        "Alias for :tools:osrs-mcp:removeOsrsMcp (strip MCP entries, optional Claude global + install cleanup)."
    dependsOn(":tools:osrs-mcp:removeOsrsMcp")
}

tasks.register("runMcp") {
    group = "MCP"
    description = "Runs the osrs-mcp stdio MCP server (alias for :tools:osrs-mcp:runMcp)."
    dependsOn(":tools:osrs-mcp:runMcp")
}

tasks.register("lintGamevals") {
    group = "verification"
    description = "Alias for :or-cache:lintGamevals (checks every quoted gameval symbol resolves)."

    dependsOn(":or-cache:lintGamevals")
}

tasks.register<JavaExec>("install") {
    group = "installation"
    description = "Runs the complete RS Mod server installation task."

    mainClass.set("org.rsmod.server.install.GameServerInstallKt")
    classpath = sourceSets["main"].runtimeClasspath

    dependsOn(":or-cache:freshCache")

    val exampleConfig = file("game.example.yml")
    val targetConfig = rootProject.projectDir.resolve("game.yml")

    doLast {
        exampleConfig.copyTo(targetConfig, overwrite = true)
        logger.lifecycle("Installation process completed.")
    }

    finalizedBy("elysiumPublishClientKey")
}

tasks.register<Exec>("elysiumRealm") {
    group = "elysium"
    description =
        "Applies Elysium's realm configuration (name, login message, XP rates) to the embedded database."

    workingDir = rootProject.projectDir
    commandLine("bash", "tools/elysium/apply-realm-config.sh")
}

tasks.register<Exec>("elysiumPublishClientKey") {
    group = "elysium"
    description =
        "Publishes the server's RSA public modulus in the client jav_config."

    workingDir = rootProject.projectDir
    commandLine("bash", "tools/elysium/publish-client-key.sh")
}

tasks.register<JavaExec>("cleanInstall") {
    group = "installation"
    description = "Cleans up any partial or corrupted artifacts from previous RS Mod installations."

    args = getArgsFromProperty("rsmodInstallClean")
    mainClass.set("org.rsmod.server.install.GameServerCleanInstallKt")
    classpath = sourceSets["main"].runtimeClasspath

    doFirst { logger.lifecycle("Starting clean up of any previous installation attempts...") }
    doLast { logger.lifecycle("Clean-up process completed. You can now run the `install` task.") }

    finalizedBy("install")
}

tasks.register<JavaExec>("generateRsa") {
    group = "security"
    description =
        "Generates RSA network keys when .data/game.key or .data/client.key is missing."

    val gameKey = layout.projectDirectory.file(".data/game.key")
    val clientKey = layout.projectDirectory.file(".data/client.key")
    onlyIf { !gameKey.asFile.isFile || !clientKey.asFile.isFile }

    args = getArgsFromProperty("rsa")
    mainClass.set("org.rsmod.server.install.GameNetworkRsaGeneratorKt")
    classpath = sourceSets["main"].runtimeClasspath

    doFirst { logger.lifecycle("Starting the rsa-key generation process...") }
    doLast { logger.lifecycle("RSA generation process completed.") }
}

tasks.register<JavaExec>("setupLogbackNovice") {
    description = "Copies the novice logback configuration."

    mainClass.set("org.rsmod.server.install.GameServerLogbackCopyKt")
    classpath = sourceSets["main"].runtimeClasspath

    doFirst { logger.lifecycle("Starting logback copy for novice configuration...") }
    doLast { logger.lifecycle("Logback novice configuration copied successfully.") }
}

tasks.register<JavaExec>("setupLogbackAdvanced") {
    description = "Copies the novice logback configuration."

    mainClass.set("org.rsmod.server.install.GameServerLogbackCopyKt")
    classpath = sourceSets["main"].runtimeClasspath
    args = listOf("--advanced-logback")

    doFirst { logger.lifecycle("Starting logback copy for advanced configuration...") }
    doLast { logger.lifecycle("Logback advanced configuration copied successfully.") }
}

fun getArgsFromProperty(propertyName: String): List<String> {
    val argsProp = project.findProperty(propertyName)
    return argsProp?.toString()?.split(" ") ?: emptyList()
}

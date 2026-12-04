Pinned Elysium client feed (OSRS revision 241 / RuneLite 1.13.4)

bootstrap.json       — artifact list (paths under /client/241/repo/)
bootstrap.json.sha256 — signature (Elysium launcher certificate)
runelite.crt         — public cert (also embedded in Elysium.jar)
repo/                — mirrored jars (not fetched from repo.runelite.net at play time)

Elysium.jar reads this feed from runelite.bootstrap in launcher.properties.

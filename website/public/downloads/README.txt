Elysium client downloads

Recommended: Elysium.jar
  java -jar Elysium.jar
  Press Play — it downloads the pinned client (RuneLite 1.13.6, revision 242),
  patches it for this server and starts it. The server's RSA modulus is read
  from its jav_config, so the same launcher works against any Elysium server.

macOS .dmg note
  The .dmg is signed with a Developer ID certificate. If macOS still blocks it
  after a browser download, remove the quarantine flag:
    xattr -dr com.apple.quarantine /Applications/Elysium.app
  then open the app again.

Game server: play.elysiumrs.com:43594
jav_config: https://play.elysiumrs.com/jav_config.ws
world_list: https://play.elysiumrs.com/worldslist.ws

1. Create an account at https://elysiumrs.com/register
2. Download the launcher from https://elysiumrs.com/play
3. Press Play, wait for the client download, then log in

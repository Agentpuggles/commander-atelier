<div align="center">
<img src="game/assets/icon.svg" width="76" alt="">
<h1>Commander Atelier</h1>

**Four seats. One table. A front-row view of every attack.**

Godot 4.8 · Forge Desktop 2.0.16 · JDK 17 · Linux

[Play](#first-game) · [Controls](#around-the-table) · [Playtesting](#playtesting) · [Contributing](CONTRIBUTING.md)

<img src="docs/table.png" width="100%" alt="The four player mats viewed from above, with commanders along the center of the table">
</div>

A tabletop client for four-player Commander. Forge handles the rules and computer opponents. Godot draws the table and keeps the action readable from your seat.

- **See the attack coming.** Follow red attack arrows and blue blocks. The combat list keeps attackers, targets and blockers visible when the camera is across the table.
- **Read at your pace.** Automatic previews skip your plays and opponents’ basic lands. Pin a spell, read its rules or step through the play history.
- **Pick a deck by its commander.** Browse the decks as pictures, filter them by colour, and see the mana curve before you play.
- **Look back at the game.** Recent plays stay listed at the left. At the end, a chart shows everybody's life turn by turn and how each player went out.
- **Choose your opponents.** Mix Cautious, Normal, Reckless, Hard and Hardest profiles at the same table. Set how long the computer pauses between actions.

## First game

**Linux PC • CachyOS KDE Plasma and Zorin OS GNOME • x86-64**

1. Download **Commander-Atelier-Linux.tar** from the release or get it from the host.
2. Right-click the archive and choose **Extract Here**. Double-click **Commander-Atelier-x86_64.AppImage** and choose **Run** if asked.
3. Choose **Play alone** and pick a deck. Next time, search for **Commander Atelier** in your application menu.

The AppImage includes Godot, Java, Forge and the Commander precons. No terminal, administrator privileges or FUSE setup is needed. Internet access loads uncached card, token and commander pictures from Scryfall. The menu asks for the commanders of the decks it shows. Run the same release on each computer for multiplayer.

If you received the bare AppImage, enable **Properties → Permissions → Allow executing file as program** or **Is executable** if necessary. The archive preserves this permission. Allow space for an installed copy and temporary extraction.

First launch saves the AppImage under `~/.local/share/commander-atelier/bin/` and installs a user menu entry and icon. Running an updated download replaces the installed copy. To uninstall, remove the bin folder, `~/.local/share/applications/commander-atelier.desktop` and `~/.local/share/icons/hicolor/scalable/apps/commander-atelier.svg`. Keep the rest of the data folder for decks and saves. A custom XDG_DATA_HOME replaces ~/.local/share.

## Updates and multiplayer

If you have v0.1.0, [download the latest Linux archive](https://github.com/Agentpuggles/commander-atelier/releases/latest/download/Commander-Atelier-Linux.tar) once and run the extracted AppImage. Use your application menu after that.

Starting with v0.1.1, the installed app checks GitHub for a signed update on launch. Choose **Update & Restart** or **Later**. Click the version on the main menu to check again. Updates are optional, and the game can start offline. Leave multiplayer before updating. Host and guests must use the same version, including when returning to a saved game.

## Build from source

These steps are for developers. Players can use the packaged app above.

Use Linux with Bash, flock, Godot 4.8 on your PATH as `godot`, and JDK 17 with both `java` and `javac`. Download [Forge Desktop](https://github.com/Card-Forge/forge/releases) separately. The bridge was tested with **2.0.16**. Other releases can change the Java API.

Extract Forge into `Forge/` beside `Play.sh`, or point the launcher at the folder containing `res/` and one `forge-gui-desktop-*-jar-with-dependencies.jar`.

```bash
FORGE_HOME="/path/to/forge-desktop" ./Play.sh
```

The first start compiles the bridge and imports the art. Choose **Play alone**, pick a deck and three opponents, then **Start game**. Use a Forge precon or put a Commander .dck file in `decks/` before first launch. Card pictures load on demand over the network.

Save data defaults to `~/.local/share/commander-atelier`, respecting XDG_DATA_HOME. Add further decks to the data folder's `decks/` directory. Set ATELIER_DATA to an absolute path for an independent profile.

### Publishing an update

For the maintainer, commit the reviewed changes on main, then run `scripts/publish.sh` from the original signing checkout. It increments the patch version if needed, uses the latest commit titles for notes (override with `docs/releases/vX.Y.Z.md`), packages and tests, signs the update record, pushes main and publishes a GitHub release after checking the draft uploads. It uses the GitHub CLI, OpenSSL, Python 3, desktop-file-utils, Godot and the packaging tools below. The private signing key lives outside the tracked tree at `.git/atelier-release.pem`. Back it up privately. Never include it with a release.

### Play with a friend

Use the same version on both computers. Choose **Play with friends → Host**, add a friend seat, and open the table. For playit.gg select Custom UDP, set Proxy Protocol to None and point it at the address shown in the lobby (normally `127.0.0.1:36777`). Keep the agent running. Paste the public address with its port, then send the complete **Copy invite** line privately. Your friend chooses **Join**, pastes the invite, picks a deck and marks ready.

Keep the host open if a guest disconnects. Guests retry after a network drop. Relaunch after a crash to try the saved UDP seat automatically. After a normal exit use **Back to your friend's table**. A saved seat expires after 24 hours.

### Packaging a release

From the Git checkout, with Forge configured, run `game/pack/build.sh --download`. It downloads checksum-pinned tools, compiles the bridge and packages a private Java runtime, Godot, source and licenses. Build tools include Git, Bash, curl, bsdtar, GNU tar, gzip, binutils and rsvg-convert. The outputs in `build/` are the AppImage, checksum and permission-preserving tar archive. Attach the archive to a release for easy installation. Keep personal assets out of the tracked game directory.

## Around the table

| Action | Control |
| --- | --- |
| Follow turns and face the active mat | V → Follow turns |
| Review life changes by turn | L, then the previous or next turn button |
| Save a local bug report | F8. Review your hand and chat in the screenshot before sharing. |
| Play a highlighted card | Click or drag from hand |
| Inspect a hand card | Hover and hold Alt or Z |
| Pin a card / close the reader | X / X or Esc |
| Browse a pinned hand card / inspect an attacker | Left and right arrows / hover its combat row |
| Block | Choose an attacker in the list, then a legal blocker on your mat |
| Accept the green action | Space |
| Focus your mat or another seat | F2 or F3–F5 |
| Overview / camera settings | Home / V |
| Glance at the whole table | Hold Tab, let go to return |
| Read a recent play | Hover it in the list at the left, click to pin |
| Pan / orbit / zoom | Right drag or WASD / middle drag / wheel |
| Review plays / pause solo game | I / P |
| Tidy the mat / show help | R / H |

## Playtesting

Run `./scripts/test.sh` for offline layout, camera, preview and combat checks. No Forge installation is needed for these checks.

For an accelerated match with the real engine, install Gamescope and run `./scripts/playtest.sh` with Forge configured as above. An optional first argument selects a deck by name. The test player exercises the controls with randomized moves. It is useful for finding stuck prompts and visual bugs. Its win rate says little about a deck.

Results go under `playtests/` with a separate save, screenshots, combat events and sound cue timestamps. Dummy audio logs events without playing them through speakers. Review the final turn summary for late or rejected actions.

## Project map

| Folder | Contents |
| --- | --- |
| [game/src](game/src) | Table layout, interaction, HUD, effects and audio |
| [bridge/src/vc](bridge/src/vc) | Forge integration, card state and player prompts |
| [game/art](game/art) | Room, texture and sound generators |
| [scripts](scripts) | Offline checks and full match runner |

## Credits and license

An unofficial fan project built with [Godot](https://godotengine.org/) and [Forge](https://github.com/Card-Forge/forge). See the inherited [GPL v3 license](LICENSE). Magic trademarks and third-party card art belong to their respective owners. The Forge runtime, deck collection, card image cache and personal music are excluded from this repository.

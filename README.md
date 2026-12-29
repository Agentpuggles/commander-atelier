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
- **Choose your opponents.** Mix Cautious, Normal, Reckless, Hard and Hardest profiles at the same table. Set how long the computer pauses between actions.

## First game

Use Linux with Bash, flock, Godot 4.8 on your PATH as `godot`, and JDK 17 with both `java` and `javac`. Download [Forge Desktop](https://github.com/Card-Forge/forge/releases) separately. The bridge was tested with **2.0.16**. Other releases can change the Java API.

Extract Forge into `Forge/` beside `Play.sh`, or point the launcher at the folder containing `res/` and one `forge-gui-desktop-*-jar-with-dependencies.jar`.

```bash
FORGE_HOME="/path/to/forge-desktop" ./Play.sh
```

The first start compiles the bridge and imports the art. Choose **Play alone**, pick a deck and three opponents, then **Start game**. Use a Forge precon or put a Commander .dck file in `decks/` before first launch. Card pictures load on demand over the network.

Save data defaults to `~/.local/share/commander-atelier`, respecting XDG_DATA_HOME. Add further decks to the data folder's `decks/` directory. Set ATELIER_DATA to an absolute path for an independent profile.

## Around the table

| Action | Control |
| --- | --- |
| Play a highlighted card | Click or drag from hand |
| Block | Choose an attacker in the list, then a legal blocker on your mat |
| Accept the green action | Space |
| Focus your mat or another seat | F2 or F3–F5 |
| Overview / camera settings | Home / V |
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

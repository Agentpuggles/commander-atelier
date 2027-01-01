# Commander Atelier

Play four-player *Magic: The Gathering* Commander on a 3D tabletop for Linux. Bring a deck list or pick a Forge precon. Play solo against three computer opponents, or invite friends and let the computer fill the empty seats.

![Commander Atelier gameplay](docs/trailer.gif)

[Download the trailer with sound (MP4, 21 MB)](https://github.com/Agentpuggles/commander-atelier/raw/main/docs/commander-atelier.mp4) · [Set up a Git clone](#set-up-a-git-clone) · [Controls](#table-controls)

## Start your first game

### Linux AppImage (x86-64)

The AppImage bundles Godot, Java, and Forge. If you downloaded the Linux tar archive, extract it first. In the folder containing the AppImage, run

```bash
chmod +x Commander-Atelier-x86_64.AppImage
./Commander-Atelier-x86_64.AppImage
```

The first launch adds **Commander Atelier** to your applications menu. Launch a new AppImage once to update that installed copy. For a one-off run without changing the menu or installed copy, use `./Commander-Atelier-x86_64.AppImage --portable`. Both modes use the same [player data](#player-data). An internet connection is needed for uncached card art.

### Play solo

1. Once Forge loads, choose **Play alone**. Pick a deck for each seat or leave the choices random.
2. Choose **Start game**, then keep your opening hand or take a mulligan.
3. When you have priority, click a highlighted card or drag it onto the table. Press **Space** to take the green action.

**Lost track of a play?** Press **P** to pause the computer players in solo mode, then **I** to review recent plays. Press **P** again to resume.

### Adjust effects and sound

Commander arrivals have a gold burst and a rising chime. Blue sparks mark blocks, and heavy hits send a pulse around the affected life counter. In **Settings**, choose **Normal** or **High** graphics for these effects. Use **Effects** to adjust card and combat sounds separately from **Alerts**. During a game, press **V** and turn on **Reduced motion** to disable the bursts without muting the sounds.


## Play with friends

Use the same version of Commander Atelier on each computer. The host runs Forge for the table.

- **Host** — Choose **Play with friends → Host**, assign the other seats to friends or computers, and choose **Open the table**. Follow the connection instructions, then select **Copy invite** and send it to your friends.
- **Guests** — Choose **Play with friends → Join**, paste the invite, and select **Join**. Pick a deck and click **I am ready**.
- **Host** — Once everyone is ready, choose **Start the game**.

### Connection and recovery

For playit.gg, use Custom UDP with Proxy Protocol off and the local address shown in the lobby (normally `127.0.0.1:36777`). Share the complete invitation privately. The top bar shows round-trip latency for UDP. The host sees the slowest connected guest. Green means under 120 ms, amber under 250 ms, and red 250 ms or higher.

Guests retry after network drops. If the guest game crashes, relaunch the same copy to automatically try the last active UDP seat. The host must keep the table open. After a normal exit use **Back to your friend's table**. The saved seat expires after 24 hours. The host can remove a disconnected guest, which gives up that seat.

### Report a problem

During a match press **F8** or **Esc → Report a bug**. The game opens a local folder under `reports` in the game data directory containing a screenshot, a public board summary and up to 100 recent diagnostic events. Nothing is uploaded. Check the screenshot for private cards, chat and names before sharing.

## Bring your own deck

Open **Decks → Add your own deck…** and paste a plain-text export with one entry per line, such as `1 Sol Ring`. If the list omits the commander, enter its name in the commander field. For partners, use `Name A + Name B`. Choose **Add deck**.

You can also put Forge `.dck` files or plain-text `.txt` lists in the [player data folder](#player-data) under `decks/`. Reopen **Decks** to see them.

## Table controls

Your blue mat is at the lower left in the overview. The upper mats face their owners. Each player keeps life and exile on their left, with the library and graveyard on their right. Commanders and partners sit in the center strip.

| Action | Control |
| --- | --- |
| Show all controls | **H** |
| Return to your mat | **F2** or **My mat** |
| Focus another player | **F3**, **F4**, **F5** |
| See the whole table | **Home** or **Overview** |
| Pan or zoom | Right-drag or **WASD** to pan. Scroll to zoom toward the pointer. |
| Orbit or tilt | Middle-drag or **Shift + right-drag**. Move sideways to rotate or vertically to tilt from 35° to 90°. |
| Choose a camera angle | **V** → **Low** (45°), **Seated** (70°), or **Overhead** (90°) |
| Follow the active player | **V** → **Follow turns**. Off by default. The camera returns to your mat when you choose blockers. |
| Peek at the whole table | Hold **Tab**. Release to restore your pan, zoom and rotation. |
| Review turns | **L** opens the log. Use the arrows to change turns and **Latest** to return to live play. |
| Inspect a card in hand | Hover over it |
| Rearrange permanents | Drag within their area. Press **R** to tidy up. |

Focusing a far mat turns the camera 180° to read that player's cards upright. Your hand stays upright. Overview restores the original table orientation.

### Read combat and turn history

During combat, the right panel shows attackers, targets, blocker stats and key attacking abilities. Red rows are unblocked, blue rows have blockers, and gold marks a selection. The preview estimates damage to you before the damage step, including double strike, trample, marked damage and deathtouch. It checks the 21-damage threshold separately for each commander. It assumes attackers survive and assign maximum excess damage. Responses, prevention and other abilities can change the result.

The **L** log keeps the last 100 turns observed in this session. Each life change shows the net gain or loss for the turn, followed by the ending total in parentheses.

### Find a card or review a play

**Field** lists a player's entire battlefield, including cards that no longer fit on the mat. **Hand** shows your cards. Search a pile by name, type, or rules text. Each word can match a different part of the card, so `bird flying` finds Birds with flying. Use **Highlighted only** to narrow the list to the current decision.

**I** or **Plays** opens the play history. Automatic previews skip your plays and opponents’ basic lands, but the history keeps them. Choose **Pin** to hold a preview, use **←** and **→** to step through plays, and choose **Rules** for readable card text.

Press **V** to change preview size, duration, and filters. In solo games, enable **Wait while I read** and select **Until closed** to read at your own pace.

| Preview filter | What appears |
| --- | --- |
| Standard | Opponents’ spells, abilities, and nonbasic lands |
| No lands | Spells and abilities |
| Spells only | Spells only. Activated and triggered abilities are skipped. |
| Targets me | Plays that explicitly target you or your cards. Untargeted effects such as board wipes can slip through. |

## Set up a Git clone

Git excludes the Forge runtime, local decks, imported assets, and build cache. Unpack Forge Desktop into `Forge/` beside `Play.sh`. The bundled copy uses Forge **2.0.16**. The directory must contain `res/` and exactly one `forge-gui-desktop-*-jar-with-dependencies.jar`.

If your folder includes `Forge/`, open a terminal beside [Play.sh](Play.sh) and run the launcher. Keep the folder together if you move it.

```bash
./Play.sh
```

The launcher needs Godot, a JDK with both `java` and `javac`, Bash, and `flock`. This copy was tested with Godot 4.8 and JDK 17. The first launch can take a moment while Godot imports assets and the launcher compiles the Java bridge. Uncached card art needs an internet connection.

If Forge is already installed elsewhere, point the launcher at its directory.

```bash
FORGE_HOME="/path/to/forge-desktop" ./Play.sh
```

Forge supplies Commander precons, so you can start without a personal deck collection. After the first launch, run the table layout check from the project root with the following command.

```bash
VC_START=/dev/null godot --headless --path game res://src/test_table.tscn
```

## Player data

The default folder is `~/.local/share/commander-atelier/`. If set, `XDG_DATA_HOME` replaces `~/.local/share`. Set `ATELIER_DATA` to override the entire folder.

Back up `save.json`, `settings.json`, and `decks/` to keep your game, preferences, and decks. The source launcher copies bundled `.dck` files from the project’s `decks/` folder on initial setup. Add new files directly to your player data folder afterward.

## Credits and license

An unofficial fan project built with [Godot](https://godotengine.org/) and [Forge](https://github.com/Card-Forge/forge). See the inherited [GPL v3 license](LICENSE) and [Contributing](CONTRIBUTING.md). Magic trademarks and third-party card art belong to their respective owners.

Commander Atelier is unofficial Fan Content permitted under the [Fan Content Policy](https://company.wizards.com/en/legal/fancontentpolicy). Not approved/endorsed by Wizards. Portions of the materials used are property of Wizards of the Coast. ©Wizards of the Coast LLC.

# Working on Commander Atelier

1. Create a branch and run `./scripts/test.sh` before changing the table.
2. Keep rules and legal choices in Forge. Send stable card handles across the bridge. Keep interpolation and sound timing in Godot.
3. Test changes at a focused seat and in overview. Include a tapped card, a crowded board, an off-screen attacker and a blocked attacker when relevant.
4. Run the offline checks again. For bridge or combat changes, run `./scripts/playtest.sh` and inspect the turn summary. Listen on real speakers before signing off on the mix.
5. Describe the observed problem, expected result, changes and checks in the pull request.

Keep personal decks, network addresses, game saves, private logs, credentials and third-party card art out of commits and issues. Use synthetic board fixtures for public screenshots.

# ForeverPVPLog

A World of Warcraft: Forever addon (client 1.60.1, Interface 16001) that keeps
every PvP encounter forever, in two separate lists:

- **World PvP**: every fight against another player outside an instance, and duels.
- **Battlegrounds**: one entry per match, with the result, your numbers and the
  final scoreboard.

Entries are saved account-wide in `ForeverPVPLogDB` and are never pruned.

## Commands

| Command | What it does |
|---------|--------------|
| `/pvplog` (or `/fpl`) | Open or close the log |
| `/pvplog world` | Open the open-world list |
| `/pvplog bg` | Open the battleground list |
| `/pvplog options` | Open the options: chat lines, debug mode, window size and lock |
| `/pvplog stats` | Print your totals in chat |
| `/pvplog announce` | Turn the chat line for each new entry on or off |
| `/pvplog lock` | Lock or unlock the window's position and size |
| `/pvplog reset` | Put the window back in the middle at its first size |
| `/pvplog debug` | Turn debug mode on or off: tracking notes in chat, and a saved log of blocked actions and errors |
| `/pvplog log` | Show the debug log (debug mode only) |
| `/pvplog log clear` | Empty the debug log |

In the window: click an entry for its details, type in Search to filter by
player, guild, zone, battleground or date, and use Delete entry to remove a
wrong one. Drag the title bar to move it and the bottom right corner to resize
it; both are remembered.

**Options** in the title bar turns each chat line on or off (the login line,
world PvP entries, battleground entries, debug mode), locks the window, sets
whether Escape closes it, and changes its scale and background.

## How it tracks without a combat log

This client blocks addons from the combat log and hides some values while you
fight ("secret values"). So the log is pieced together from what is left:

| What | Where it comes from |
|------|---------------------|
| Who you fought | Your target, mouseover and nameplates: enemy players who are fighting or have you targeted |
| That it was a fight | `UNIT_COMBAT` hits, an honor-kill line, a death recap naming a player, or the damage meter |
| Their death | The honor-kill chat line, your target dying, `PARTY_KILL` for your killing blow |
| Your death and killer | `PLAYER_DEAD` and the game's death recap (`C_DeathRecap`) |
| Damage numbers | The built-in damage meter (`C_DamageMeter`), read a moment after combat ends, the way Details does |
| Battleground result and scoreboard | `PVP_MATCH_COMPLETE` and the scoreboard, which only reads once the match is over |

Known limits: an opponent you never targeted, who never targeted you in view,
and who neither died nor killed you can only be picked up through the damage
meter. When the death recap cannot be read, the killer is the last enemy who
had you targeted and is shown as "probably killed you".

## Install

Download the zip from the
[Releases page](https://github.com/ChrisMiho/ForeverPVPLog/releases), unzip it into
`World of Warcraft\_forever_\Interface\AddOns\`, and restart the game.

## Development

`scripts/build.sh` builds the addon as a release would and installs it into the
game; then `/reload`. `luacheck .` and `busted` must pass. `CLAUDE.md` has the
conventions.

## License

GPL-3.0, see `LICENSE`.

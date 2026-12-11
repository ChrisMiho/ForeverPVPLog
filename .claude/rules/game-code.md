---
paths:
  - "src/**/*.lua"
  - "ForeverPVPLog.toc"
---

# Game-facing code

- Read the comment block at the top of the file first: it says what this client gives
  that module and what it withholds, and was learned in real fights and matches.
- Every value the game hands over may be secret. Pass it through `ns.Plain`, `ns.Call`
  or `ns.Field` (`src/Util.lua`) before comparing, indexing, concatenating or saving it.
  An unreadable value means "wait and retry" or "record nothing", never a guess stored
  as fact; a guess that is kept is marked as one (the `p` "probably" flag on a foe).
- Register events with `ns.On` and timers with `ns.After`, so an error is caught, told
  once and written to the debug log instead of breaking the game's UI.
- A change to the shape of `ForeverPVPLogDB` must still load every entry an older
  version saved (`src/Store.lua` describes the shape). Entries are never pruned.
- Logic that needs no WoW API should be reachable from a busted test.
- Agents cannot run the game. After a change a player can see, tell the user exactly
  what to do in game and what they should see.

# Changelog

All notable changes to this addon are listed here.
Versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

- First beta: every open-world PvP fight, duel and battleground match is logged
  and kept, in two lists, with a search box and a detail pane (`/pvplog`).
- The window can be resized from its bottom right corner; the list shows more
  rows and the detail pane widens. Its size and position are remembered.
- New Options panel (the Options button in the title bar, or `/pvplog options`):
  turn the login line, world PvP lines, battleground lines and debug mode on or
  off, lock the window, choose whether Escape closes it, and set its scale and
  background.
- New commands: `/pvplog lock` and `/pvplog reset`.
- Your pet's killing blow on a player now counts as your killing blow.
- Debug mode now saves any honor line the addon could not read, and any
  killing blow in a PvP fight that was unreadable or not yours, to the debug
  log (`/pvplog log`), to track down kills that were logged as "No kill". It
  also notes why a fight was saved without damage numbers and what the game's
  recap of an enemy's death held.

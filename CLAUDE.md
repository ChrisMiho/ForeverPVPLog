# ForeverPVPLog

World of Warcraft: Forever addon (Lua 5.1, Interface 16001) that logs every PvP
encounter, open-world fights and battlegrounds, and never prunes them. Saved
account-wide in `ForeverPVPLogDB`. `README.md` is the player-facing description; the
comment block at the top of each `src/` file holds the "why" for that module.

## Commands

Run from the repo root. On Windows, `.sh` scripts need Git Bash.

| Task | Command |
|------|---------|
| Install tools (once) | `luarocks --lua-version 5.1 install luacheck` and `... install busted` |
| Lint | `luacheck .` |
| Unit tests | `busted` |
| One test file | `busted spec/Util_spec.lua` |
| Build, zip and install into the game | `scripts/build.sh` |
| Build and zip only | `scripts/build.sh --no-install` |

Lint and tests must pass before work is done; the Stop hook (`.claude/hooks/check.sh`)
runs both when Lua files changed, and CI runs them on `main`, pull requests and tags.
When reporting work as done, show the command you ran and its result.

## Conventions

- Every file starts with `local addonName, ns = ...` (or `local _, ns = ...`); share
  through `ns`, never new globals.
- Declare every WoW API used in `.luacheckrc` `read_globals`, every global created in
  `globals`.
- New `src/` files go in `ForeverPVPLog.toc` above `src\Init.lua`, and are left out of
  builds until `git add`ed.
- Keep each file's header comment true: when what the client gives or withholds turns
  out different, fix the comment in the same change.
- Player messages go through `ns.Print`; tracking notes through `ns.Debug`.
- Tabs for Lua indentation (`.editorconfig`).
- Add a line under `## [Unreleased]` in `CHANGELOG.md` for each player-facing change,
  and keep the command table in `README.md` in step with `src/Init.lua`.

## Gotchas

- The client blocks the combat log and returns secret values that throw when compared,
  indexed or concatenated: never register `COMBAT_LOG_EVENT_UNFILTERED`; pass every
  value from the game through `ns.Plain` / `ns.Call` / `ns.Field` first.
- Damage-meter and scoreboard values are secret during combat or a match and readable
  only for a short window afterwards; the retry timings in `src/Meter.lua` and
  `src/Battleground.lua` come from watching the real client. Do not shorten or remove them untested.
- The log is the player's history. Never drop, rewrite or prune saved entries, and never
  record a guess as fact.
- The packager replaces the version token `@project-version@` in every file: it belongs
  in the `.toc` only, never in `src/`. A copy placed in the game by hand shows the raw
  token; install with `scripts/build.sh`.
- `scripts/build.sh` fails inside a git worktree ("No Git, SVN, or Hg checkout found");
  build from the main checkout.
- Other addons in the game's `AddOns` folder (Details, social_diary) are reference
  reading for how this client behaves. Never edit them, and do not copy their code in.

## Verifying in game

Agents cannot run the game. Finish what lint and tests cover, then give the user the
exact steps to try in game and what they should see (`/pvplog debug` turns on tracking
notes and a saved log of errors and blocked actions; `/pvplog log` shows it).

## Git and releases

- Work on a branch and open a pull request into `main`; do not push to `main` directly.
- Commit messages: `feat:`, `fix:`, `docs:`, `chore:`, `test:`, then what changed for
  the player or the developer, in plain words.
- Do not tag or push tags unless asked. Steps and conditions are in the `/release`
  skill. Nothing is called a beta or a release that the user has not played.
- Commit with the GitHub no-reply address; write no local paths or emails into the repo.

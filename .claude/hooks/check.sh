#!/usr/bin/env bash
# Stop hook: when Lua or lint/test config has uncommitted changes, run luacheck
# and busted; exit 2 (sends Claude back to work with the output) if either fails.
# Skips quietly when nothing relevant changed or the tools are not installed.
cd "${CLAUDE_PROJECT_DIR:-$(dirname "$0")/../..}" || exit 0
# luarocks puts its tools here ("--local" on macOS/Linux, the Windows default),
# and on Windows they are .bat files Git Bash only finds by their full name.
PATH="$HOME/.luarocks/bin:${APPDATA:+$APPDATA/luarocks/bin:}$PATH"

tool() {
	command -v "$1" 2>/dev/null || command -v "$1.bat" 2>/dev/null
}

changed="$(git status --porcelain -- '*.lua' '*.toc' .luacheckrc .busted 2>/dev/null)"
[ -n "$changed" ] || exit 0

luacheck="$(tool luacheck)"
busted="$(tool busted)"
[ -n "$luacheck" ] && [ -n "$busted" ] || exit 0

out="$("$luacheck" . --no-color -q 2>&1)" || {
	echo "luacheck failed:" >&2
	echo "$out" >&2
	exit 2
}
out="$("$busted" -o utfTerminal 2>&1)" || {
	echo "busted failed:" >&2
	echo "$out" | tail -60 >&2
	exit 2
}
exit 0

---
paths:
  - "spec/**/*.lua"
---

# Tests

- Load addon files with `LoadAddonFile(path, ns)` (`spec/helper.lua`), the way the game
  runs them.
- Every WoW global a spec stubs is saved before and restored after each test (the
  `STUBBED` list in `spec/Util_spec.lua`).
- Stub secret values with a unique table and
  `_G.issecretvalue = function(v) return rawequal(v, secret) end`.
- For a bug, write the failing test first and watch it fail for the right reason.
- A test must be able to fail: check that the code under test, not the fixture, makes
  it pass.
